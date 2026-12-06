"""AI-A (P_pp LSTM) in PyTorch -- port of
StageA1_Generate_PPRisk_Dataset.m + StageA1_Train_PPRisk_LSTM.m +
localPredictPpp (StageA1_ModelValidation_FrozenAI.m).

Usage:
    python -m ai.lstm_pprisk gen   --out data/pprisk.npz       # seeds 10001-10100
    python -m ai.lstm_pprisk train --data data/pprisk.npz --model models/ai_a.pt
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

import numpy as np
import torch
import torch.nn as nn

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from hosim import SimParams, make_scenario, HandoverEngine, DesignAPolicy  # noqa: E402
from hosim.engine import EP_COMPLETED  # noqa: E402

WINDOW_LEN = 92
CLASS_NAMES = ("Ordinary", "PingPong")
TRAIN_SEEDS = range(10001, 10086)   # B1 seed-pool wall
VAL_SEEDS = range(10086, 10101)


# --------------------------------------------------------------------------
# 1) Dataset generation (backbone only, aiDataGenerationMode)
# --------------------------------------------------------------------------
def episodes_to_examples(res: dict, sinr: np.ndarray, W: int = WINDOW_LEN):
    """P_pp label rule: completed episodes with history only;
    event 0 -> Ordinary(0), 1 -> PingPong(1), HOF (2/3) excluded."""
    ep, ev = res["episode_log"], res["event_log"]
    serv_bs = res["serving_bs_log"]
    outcome = {(int(u), int(t)): int(o) for u, t, _, _, o in ev}
    X, Y = [], []
    for u, cand, t_open, t_close, reason, _, hist in ep:
        if reason != EP_COMPLETED or hist != 1:
            continue
        o = outcome.get((int(u), int(t_close)))
        if o not in (0, 1):
            continue
        u, cand, ti = int(u), int(cand), int(t_open) - 1
        sb = int(serv_bs[u, ti])
        X.append(np.stack([sinr[u, sb, ti - W + 1:ti + 1], sinr[u, cand, ti - W + 1:ti + 1]]))
        Y.append(o)
    return X, Y


def generate_dataset(seeds, p: SimParams, W: int = WINDOW_LEN):
    eng = HandoverEngine(p, mode="latch", window_len=W)
    pol = DesignAPolicy(data_generation=True, h_base=p.hysteresis, ttt=p.ttt_duration)
    X, Y = [], []
    for s in seeds:
        sc = make_scenario(s, p)
        x, y = episodes_to_examples(eng.run(sc.sinr, sc.fail_rand, pol), sc.sinr, W)
        X += x
        Y += y
        print(f"  seed {s}: {len(y)} examples ({sum(y)} ping-pong)", flush=True)
    return np.asarray(X, np.float32), np.asarray(Y, np.int64)


# --------------------------------------------------------------------------
# 2) Model -- same architecture as the MATLAB layer array
# --------------------------------------------------------------------------
class PPRiskLSTM(nn.Module):
    """sequenceInput(2) -> LSTM(64, last) -> FC32 -> ReLU -> Dropout0.3 -> FC2.
    No input normalisation (raw dB), as in field (iv) of the protocol."""

    def __init__(self, hidden=64):
        super().__init__()
        self.lstm = nn.LSTM(2, hidden, batch_first=True)
        self.head = nn.Sequential(nn.Linear(hidden, 32), nn.ReLU(), nn.Dropout(0.3), nn.Linear(32, 2))

    def forward(self, x):                 # x: (n, 2, W)
        h, _ = self.lstm(x.transpose(1, 2))
        return self.head(h[:, -1])


def effective_number_weights(counts):
    """Cui et al. CVPR'19, beta = 1 - 1/Nmax, renormalised to count-weighted mean 1."""
    counts = np.asarray(counts, float)
    beta = 1 - 1 / counts.max()
    w = (1 - beta) / (1 - beta ** counts)
    return w / (np.sum(w * counts) / counts.sum())


def train(Xtr, Ytr, Xva, Yva, epochs=12, batch=256, lr=1e-3, patience=5, seed=777001):
    torch.manual_seed(seed)
    np.random.seed(seed)
    w = effective_number_weights(np.bincount(Ytr, minlength=2))
    net = PPRiskLSTM()
    opt = torch.optim.Adam(net.parameters(), lr=lr)
    lossf = nn.CrossEntropyLoss(weight=torch.tensor(w, dtype=torch.float32))
    Xtr_t, Ytr_t = torch.from_numpy(Xtr), torch.from_numpy(Ytr)
    Xva_t, Yva_t = torch.from_numpy(Xva), torch.from_numpy(Yva)
    best, best_state, bad = np.inf, None, 0
    for ep in range(epochs):
        net.train()
        perm = torch.randperm(len(Ytr_t))
        for i in range(0, len(perm), batch):
            idx = perm[i:i + batch]
            opt.zero_grad()
            loss = lossf(net(Xtr_t[idx]), Ytr_t[idx])
            loss.backward()
            nn.utils.clip_grad_norm_(net.parameters(), 1.0)   # GradientThreshold = 1
            opt.step()
        net.eval()
        with torch.no_grad():
            vl = lossf(net(Xva_t), Yva_t).item()
        print(f"  epoch {ep + 1}: val loss {vl:.4f}")
        if vl < best:
            best, bad = vl, 0
            best_state = {k: v.clone() for k, v in net.state_dict().items()}
        else:
            bad += 1
            if bad >= patience:
                break
    net.load_state_dict(best_state)       # OutputNetwork = best-validation-loss
    return net, w


def make_predict_fn(net: PPRiskLSTM, class_weights):
    """P_pp with the class-weight prior correction of localPredictPpp:
    Ppp = (q_pp/w_pp) / (q_ord/w_ord + q_pp/w_pp)."""
    net.eval()
    w = np.asarray(class_weights, float)

    def f(windows: np.ndarray) -> np.ndarray:
        with torch.no_grad():
            q = torch.softmax(net(torch.from_numpy(windows)), dim=1).numpy()
        a = q[:, 1] / w[1]
        return a / (q[:, 0] / w[0] + a)
    return f


def load_model(path):
    ck = torch.load(path, weights_only=False)
    net = PPRiskLSTM()
    net.load_state_dict(ck["state_dict"])
    return net, ck["class_weights"]


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    g = sub.add_parser("gen")
    g.add_argument("--out", default="data/pprisk.npz")
    g.add_argument("--n-train", type=int, default=85)
    g.add_argument("--n-val", type=int, default=15)
    t = sub.add_parser("train")
    t.add_argument("--data", default="data/pprisk.npz")
    t.add_argument("--model", default="models/ai_a.pt")
    a = ap.parse_args()
    p = SimParams()
    if a.cmd == "gen":
        print("Training pool:")
        Xtr, Ytr = generate_dataset(list(TRAIN_SEEDS)[:a.n_train], p)
        print("Internal-validation pool:")
        Xva, Yva = generate_dataset(list(VAL_SEEDS)[:a.n_val], p)
        Path(a.out).parent.mkdir(parents=True, exist_ok=True)
        np.savez_compressed(a.out, Xtr=Xtr, Ytr=Ytr, Xva=Xva, Yva=Yva)
        print(f"Saved {a.out}: train {len(Ytr)} ({Ytr.mean():.1%} PP), val {len(Yva)}")
    else:
        z = np.load(a.data)
        net, w = train(z["Xtr"], z["Ytr"], z["Xva"], z["Yva"])
        Path(a.model).parent.mkdir(parents=True, exist_ok=True)
        torch.save({"state_dict": net.state_dict(), "class_weights": w,
                    "class_names": CLASS_NAMES, "window_len": WINDOW_LEN}, a.model)
        print(f"Saved {a.model}  (class weights {np.round(w, 4)})")


if __name__ == "__main__":
    main()
