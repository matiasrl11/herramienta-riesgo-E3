# Segunda vía independiente (Python) para las métricas D4 y D5 de la herramienta.
import sys, numpy as np, pandas as pd
from scipy.stats import norm, chi2
D, RUT = sys.argv[1], sys.argv[2]
cart = pd.read_csv(f"{D}/carteras_E3.csv", dtype=str); cart = cart[cart.rut == RUT]
w = dict(zip(cart.id, cart.peso.astype(float)))
ma = pd.read_csv(f"{D}/maestro_emisores.csv", dtype=str)
ma["desde"] = pd.to_datetime(ma.desde); ma["hasta"] = pd.to_datetime(ma.hasta.replace("9999-12-31", "2262-01-01"))
s = pd.read_csv(f"{D}/precios_SCL.csv", sep=";", decimal=",", dtype={"ticker": str})
s["f"] = pd.to_datetime(s.fecha, format="%d/%m/%Y"); s = s.rename(columns={"cierre": "P"}); s["scl"] = True
n_ = pd.read_csv(f"{D}/precios_NYC.csv", dtype={"ticker": str})
n_["f"] = pd.to_datetime(n_.date); n_ = n_.rename(columns={"close": "P"}); n_["scl"] = False
pr = pd.concat([s[["f", "ticker", "P", "version", "scl"]], n_[["f", "ticker", "P", "version", "scl"]]])
dias = np.sort(pr.f.unique())
pr = pr.sort_values("version", ascending=False).drop_duplicates(["f", "ticker"])
# ticker -> id por vigencia (merge y filtro de intervalo)
def asigna(df):
    m = df.merge(ma[["id", "ticker", "desde", "hasta"]], on="ticker")
    return m[(m.f >= m.desde) & (m.f <= m.hasta)].drop(columns=["desde", "hasta"])
pr = asigna(pr)
sal = pd.read_csv(f"{D}/salidas_de_bolsa.csv", sep=";", decimal=",", dtype=str)
sal["ud"] = pd.to_datetime(sal.ultimo_dia); sal["rfin"] = sal.retorno_final.str.replace(",", ".").astype(float)
pr = pr.merge(sal[["id", "ud"]], on="id", how="left"); pr = pr[pr.ud.isna() | (pr.f <= pr.ud)]
tc = pd.read_csv(f"{D}/tipo_cambio.csv", sep=";", decimal=",")
tc["f"] = pd.to_datetime(tc.fecha, format="%d-%m-%Y"); tc = tc.sort_values("f")
pr = pr.sort_values("f")
pr = pd.merge_asof(pr, tc[["f", "clp_por_usd"]].rename(columns={"clp_por_usd": "TC"}), on="f", direction="backward")
pr["X"] = np.where(pr.scl, pr.TC, 1.0)
ev = pd.read_csv(f"{D}/eventos_corporativos.csv", dtype={"ticker": str}); ev["f"] = pd.to_datetime(ev.fecha)
ev = asigna(ev); ev["tipo"] = ev.tipo.str.upper().str.strip()
k = ev[ev.tipo == "SPLIT"].groupby(["id", "f"]).valor.prod().rename("k")
dd = ev[ev.tipo == "DIVIDENDO"].groupby(["id", "f"]).valor.sum().rename("Dv")
pr = pr.merge(k, on=["id", "f"], how="left").merge(dd, on=["id", "f"], how="left")
pr["k"] = pr.k.fillna(1); pr["Dv"] = pr.Dv.fillna(0)
pr = pr.sort_values(["id", "f"])
base = pr.groupby("id").P.shift() / pr.groupby("id").X.shift()
pr["rpx"] = (pr.P * pr.k / pr.X) / base - 1; pr["rdv"] = (pr.Dv / pr.X) / base; pr["r"] = pr.rpx + pr.rdv
ok = pr.dropna(subset=["r"])
idx = pd.Index(dias)
sal["t"] = np.searchsorted(dias, sal.ud.values, side="right")
salv = sal[sal.t < len(dias)].copy(); salv["f"] = dias[salv.t]
# índice de mercado
allr = pd.concat([ok[["f", "r"]], salv[["f"]].assign(r=salv.rfin)])
rm = allr.groupby("f").r.mean().reindex(idx, fill_value=0.0).values
okc = ok[ok.id.isin(w)]; sc = salv[salv.id.isin(w)]
def serie(col, colsal):
    a = pd.concat([okc[["f", "id", col]].rename(columns={col: "x"}), sc[["f", "id"]].assign(x=colsal(sc))])
    a["wx"] = a.id.map(w) * a.x
    return a.groupby("f").wx.sum().reindex(idx, fill_value=0.0).values
rp = serie("r", lambda d: d.rfin); px = serie("rpx", lambda d: d.rfin); dv = serie("rdv", lambda d: 0.0 * d.rfin)
# ---- D4
p4 = pd.read_csv(f"{D}/parametros_riesgo.csv").iloc[0]; a = p4.alfa; v = int(p4.ventana); z = norm.ppf(a)
sel = dias >= np.datetime64(p4.inicio); r = rp[sel]; m_ = rm[sel]; L = -r; n = len(L)
VaR = np.quantile(L, a); ES = L[L >= VaR].mean()
I = np.array([L[t] > np.quantile(L[t - v:t], a) for t in range(v, n)]).astype(int)
T, N = len(I), I.sum(); p = 1 - a; ph = N / T
xl = lambda c, q: 0 if c == 0 else c * np.log(q)
LRuc = -2 * (xl(T - N, 1 - p) + xl(N, p) - xl(T - N, 1 - ph) - xl(N, ph))
i0, i1 = I[:-1], I[1:]
n00 = ((i0 == 0) & (i1 == 0)).sum(); n01 = ((i0 == 0) & (i1 == 1)).sum(); n10 = ((i0 == 1) & (i1 == 0)).sum(); n11 = ((i0 == 1) & (i1 == 1)).sum()
p01 = n01 / (n00 + n01); p11 = n11 / (n10 + n11) if n10 + n11 else 0; pi = (n01 + n11) / (n00 + n01 + n10 + n11)
LRind = -2 * ((xl(n00 + n10, 1 - pi) + xl(n01 + n11, pi)) - (xl(n00, 1 - p01) + xl(n01, p01) + xl(n10, 1 - p11) + xl(n11, p11)))
out = dict(N_DIAS=n, RET_ACUM=np.prod(1 + r) - 1, VAR_HIST=VaR, ES_HIST=ES, VAR_NORMAL=-r.mean() + r.std(ddof=1) * z,
           ES_NORMAL=-r.mean() + r.std(ddof=1) * norm.pdf(z) / (1 - a), BT_INCUMPL_HIST=N, KUPIEC_PVALOR=chi2.sf(LRuc, 1),
           CHRIST_PVALOR_CC=chi2.sf(LRuc + LRind, 2), BETA_MERCADO=np.cov(r, m_)[0, 1] / np.var(m_, ddof=1))
# ---- D5 (subyacente)
p5 = pd.read_csv(f"{D}/parametros_D5.csv").iloc[0]
s5 = (dias >= np.datetime64(p5.inicio)) & (dias <= np.datetime64(p5.fecha_valoracion))
x = px[s5]; d = dv[s5]; n5 = len(x); V = int(p5.ventana)
out["Q_DIVIDENDOS"] = np.log1p(d[-252:].sum()); out["SIGMA_HIST"] = x[-V:].std(ddof=1) * np.sqrt(252)
for kk, vv in out.items(): print(f"{kk},{vv:.15g}")
# ---- D5 resto: curva, opciones, bonos
from scipy.optimize import brentq
import datetime as dt
tx = pd.read_csv(f"{D}/tasas_mercado.csv", comment="#")
tx = tx[tx.version == tx.groupby("instrumento").version.transform("max")].drop_duplicates("instrumento")
tx = tx[tx.estado.str.strip() == "ok"]
y = np.where(tx.tasa.abs() > 0.3, tx.tasa / 100, tx.tasa)
mm = np.where(tx.unidad.str.startswith("d"), tx.plazo / 365, np.where(tx.unidad.str.startswith("m"), tx.plazo / 12, tx.plazo))
cv = tx.convencion.values
zo = np.where(cv == "continua", y, np.where(cv == "efectiva_anual", np.log1p(y), 2 * np.log1p(y / 2)))
def Xn(m, a, b):
    f = lambda m, t: (1 - np.exp(-m / t)) / (m / t)
    return np.column_stack([np.ones_like(m), f(m, a), f(m, a) - np.exp(-m / a), f(m, b) - np.exp(-m / b)])
best = None
for a in np.arange(1, 21) * 0.25:
    for b in np.arange(11, 41) * 0.5:
        A = Xn(mm, a, b); be = np.linalg.lstsq(A, zo, rcond=None)[0]; s_ = ((zo - A @ be) ** 2).sum()
        if best is None or s_ < best[0]: best = (s_, be, a, b)
zf = lambda m: Xn(np.atleast_1d(np.asarray(m, float)), best[2], best[3]) @ best[1]
T5 = p5["T"]; r5 = float(zf(T5)[0]); out["R_T"] = r5
# sigma GARCH horizonte
V = int(p5.ventana); ga, gb = p5.garch_alfa, p5.garch_beta
h = np.zeros(n5); h[V] = x[:V].var(ddof=1); om = (1 - ga - gb) * h[V]
for t in range(V + 1, n5): h[t] = om + ga * x[t - 1] ** 2 + gb * h[t - 1]
h1 = om + ga * x[-1] ** 2 + gb * h[-1]; sl = om / (1 - ga - gb)
sg = np.sqrt(252 * np.mean(sl + (ga + gb) ** np.arange(int(p5.horizonte_dias)) * (h1 - sl)))
q = out["Q_DIVIDENDOS"]; S0 = p5.S0; K = p5.k_put * S0
def bs(K, s):
    d1 = (np.log(S0 / K) + (r5 - q + s * s / 2) * T5) / (s * np.sqrt(T5)); d2 = d1 - s * np.sqrt(T5)
    return K * np.exp(-r5 * T5) * norm.cdf(-d2) - S0 * np.exp(-q * T5) * norm.cdf(-d1), S0 * np.exp(-q * T5) * norm.cdf(d1) - K * np.exp(-r5 * T5) * norm.cdf(d2), d1
put, _, d1 = bs(K, sg); out["BS_PUT"] = put; out["PUT_DELTA"] = -np.exp(-q * T5) * norm.cdf(-d1)
out["COLLAR_K_CALL"] = brentq(lambda k: bs(k, sg)[1] - put, S0, 3 * S0, xtol=1e-12)
fv = dt.date.fromisoformat(p5.fecha_valoracion); cf = []
for _, b in pd.read_csv(f"{D}/bonos_fondo.csv").iterrows():
    v = dt.date.fromisoformat(b.vencimiento)
    if v <= fv: continue
    step = 12 // int(b.frecuencia); k = 0
    while True:
        m0 = v.year * 12 + v.month - 1 - step * k; yy, mo = m0 // 12, m0 % 12 + 1
        import calendar; d = dt.date(yy, mo, min(v.day, calendar.monthrange(yy, mo)[1]))
        if d <= fv: break
        cf.append(((d - fv).days / 365, b.nominal_usd_mm * b.cupon_anual_pct / 100 / b.frecuencia + (b.nominal_usd_mm if k == 0 else 0))); k += 1
cf = np.array(cf); Vf = lambda hh: (cf[:, 1] * np.exp(-(zf(cf[:, 0]) + hh) * cf[:, 0])).sum()
V0, Vu, Vd = Vf(0), Vf(1e-4), Vf(-1e-4)
out.update(VALOR_BONOS=V0, DURACION_MOD=(Vd - Vu) / (2 * V0 * 1e-4), CONVEXIDAD=(Vu + Vd - 2 * V0) / (V0 * 1e-8),
           CAMBIO_SHOCK_REAL=Vf(p5.shock_pb / 1e4) / V0 - 1)
# ---- D6
p6 = pd.read_csv(f"{D}/parametros_D6.csv").iloc[0]
tb = pd.read_csv(f"{D}/tbill_3m.csv", dtype=str); tb["f"] = pd.to_datetime(tb.DATE, format="%m/%d/%Y")
tb["v"] = pd.to_numeric(tb.DTB3, errors="coerce"); tb = tb.dropna(subset=["v"]).sort_values("f")
s6 = dias >= np.datetime64(p6.inicio); f6 = pd.DataFrame({"f": dias[s6]})
f6 = pd.merge_asof(f6, tb[["f", "v"]], on="f"); rf = f6.v.values / 100 / 252
r6 = rp[s6]; m6 = rm[s6]; dm = dias[s6] <= np.datetime64(p6.fin_estimacion)
e = (r6 - rf)[dm]; em = (m6 - rf)[dm]; n = len(e)
import statsmodels.api as sm
L = int(np.floor(4 * (n / 100) ** (2 / 9)))
out["T_CLASICO"] = e.mean() / (e.std(ddof=1) / np.sqrt(n))
mo = sm.OLS(e, np.ones(n)).fit(cov_type="HAC", cov_kwds={"maxlags": L, "use_correction": False})
out["T_NW"] = mo.tvalues[0]
ro = sm.OLS(e, sm.add_constant(em)).fit(cov_type="HAC", cov_kwds={"maxlags": L, "use_correction": False})
out["ALFA_ANUAL"] = 252 * ro.params[0]; out["T_ALFA_NW"] = ro.tvalues[0]
rd = r6[dm]; s0 = rd.var(ddof=1)
def rec(r, a, b, om):
    h = np.empty(len(r) + 1); h[0] = s0
    for t in range(len(r)): h[t + 1] = om + a * r[t] ** 2 + b * h[t]
    return h
ll = lambda r, h: -0.5 * np.sum(np.log(2 * np.pi) + np.log(h) + r * r / h)
bb = None
for ai in range(1, 31):
    for bi in range(50, 99):
        if ai + bi >= 99.5: continue
        a, b = ai / 100, bi / 100; l = ll(rd, rec(rd, a, b, (1 - a - b) * s0)[:-1])
        if bb is None or l > bb[0]: bb = (l, a, b)
out["GARCH_ALFA"], out["GARCH_BETA"] = bb[1], bb[2]
lam = p6["lambda"]; v6 = int(p6.ventana)
hG = rec(r6, bb[1], bb[2], (1 - bb[1] - bb[2]) * s0); hR = rec(r6, 1 - lam, lam, 0.0)
tf = np.where(~dm)[0]
hH = np.array([r6[t - v6:t].var(ddof=1) for t in tf])
Q = lambda hh: np.mean(np.log(hh) + r6[tf] ** 2 / hh)
out["QLIKE_HIST"], out["QLIKE_EWMA"], out["QLIKE_GARCH"] = Q(hH), Q(hR[tf]), Q(hG[tf])
out["MEJOR_MODELO"] = 1 + int(np.argmin([out["QLIKE_HIST"], out["QLIKE_EWMA"], out["QLIKE_GARCH"]]))
print("##")
for kk, vv in out.items(): print(f"{kk},{vv:.15g}")
