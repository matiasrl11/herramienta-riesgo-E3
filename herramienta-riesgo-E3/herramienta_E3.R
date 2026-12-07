# =============================================================================
# Examen E3 - Parte B: herramienta de riesgo (une las piezas D4, D5 y D6)
# Autor: Matias Rodriguez L.   RUT: 21030579-3
# Uso:   Rscript herramienta_E3.R <carpeta_datos> <RUT> <carpeta_salida>
# Salida principal: <carpeta_salida>/resultados_E3.csv (metrica,valor; 30 filas)
# Salidas extra:    resultados_D4.csv, resultados_D5.csv, resultados_D6.csv, backtest_D4.csv
# No modifica la carpeta de datos ni usa rutas fijas. Requiere data.table.
# =============================================================================
suppressPackageStartupMessages(library(data.table))

args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 3) stop("Uso: Rscript herramienta_E3.R <carpeta_datos> <RUT> <carpeta_salida>")
DATOS <- args[1]; RUT <- trimws(args[2]); SALIDA <- args[3]
dir.create(SALIDA, showWarnings = FALSE, recursive = TRUE)
ruta <- function(a) file.path(DATOS, a)
t_inicio <- Sys.time()
msg <- function(...) cat(sprintf("[%5.0f s] ", as.numeric(difftime(Sys.time(), t_inicio, units = "secs"))), ..., "\n", sep = "")

# --- La cartera del RUT -------------------------------------------------------
carteras <- fread(ruta("carteras_E3.csv"), colClasses = "character")
carteras[, rut := trimws(rut)]
cart <- carteras[rut == RUT, .(id = trimws(id), peso = as.numeric(peso))]
if (nrow(cart) == 0) stop("El RUT ", RUT, " no está en carteras_E3.csv")
msg("Cartera de ", RUT, ": ", nrow(cart), " emisores, suma de pesos = ", format(sum(cart$peso)))

# =============================================================================
# 1. LECTOR DE DATOS CRUDOS (reglas 1 a 6 del D4)
#    Deja, por fila emisor-día: retorno total (r), retorno de precio (rpx) y
#    la parte que viene del dividendo (rdv), con r = rpx + rdv.
# =============================================================================
a_fecha <- function(x, fmt) { u <- unique(x); as.IDate(u, format = fmt)[match(x, u)] }
a_num <- function(x, chileno) {
  if (is.numeric(x)) return(as.numeric(x))
  x <- trimws(x); if (chileno) x <- gsub(",", ".", gsub(".", "", x, fixed = TRUE), fixed = TRUE)
  as.numeric(x)
}

maestro <- fread(ruta("maestro_emisores.csv"), colClasses = "character")
maestro[, `:=`(id = trimws(id), ticker = trimws(ticker), desde = as.IDate(desde), hasta = as.IDate(hasta))]

# Lee solo fecha, ticker, cierre y versión (por nombre; si cambia el nombre, por posición).
lee_precios <- function(archivo, sep, dec, fmt, chileno, src, nombres) {
  cab <- names(fread(archivo, sep = sep, nrows = 0))
  col <- if (all(nombres %in% cab)) nombres else cab[c(1, 2, 3, 5)]
  x <- fread(archivo, sep = sep, dec = dec, select = col, colClasses = list(character = col[1:2]))
  setnames(x, col, c("fecha", "ticker", "P", "version"))
  nfil <- nrow(x)
  x[, f := a_fecha(trimws(fecha), fmt)][, fecha := NULL]
  x[, `:=`(ticker = trimws(ticker), P = a_num(P, chileno), version = as.numeric(version), scl = src == "SCL")]
  list(x = x, n = nfil)
}
a <- lee_precios(ruta("precios_SCL.csv"), ";", ",", "%d/%m/%Y", TRUE, "SCL", c("fecha", "ticker", "cierre", "version"))
FILAS_SCL <- a$n; scl <- a$x
a <- lee_precios(ruta("precios_NYC.csv"), ",", ".", "%Y-%m-%d", FALSE, "NYC", c("date", "ticker", "close", "version"))
FILAS_NYC <- a$n; nyc <- a$x
pr <- rbind(scl, nyc); rm(a, scl, nyc); invisible(gc())
msg("Precios leídos: ", FILAS_SCL, " filas SCL y ", FILAS_NYC, " filas NYC")

tc <- fread(ruta("tipo_cambio.csv"), sep = ";", dec = ",", colClasses = "character")
setnames(tc, c("fecha", "X"))
tc[, `:=`(f = a_fecha(trimws(fecha), "%d-%m-%Y"), X = a_num(X, TRUE))]
tc <- unique(tc[!is.na(f) & !is.na(X)][order(f)], by = "f", fromLast = TRUE)

ev <- fread(ruta("eventos_corporativos.csv"), colClasses = c("character", "character", "character", "numeric"))
setnames(ev, c("ticker", "fecha", "tipo", "valor"))
ev[, `:=`(ticker = trimws(ticker), f = as.IDate(fecha), tipo = toupper(trimws(tipo)))]

sal <- fread(ruta("salidas_de_bolsa.csv"), sep = ";", dec = ",", colClasses = "character")
setnames(sal, c("id", "ultimo_dia", "evento", "retorno_final"))
sal[, `:=`(id = trimws(id), ud = as.IDate(ultimo_dia), rfin = a_num(retorno_final, TRUE))]
sal <- unique(sal, by = "id")

# Regla 1: días hábiles del fondo = toda fecha de cualquiera de las dos bolsas.
dias <- sort(unique(pr$f)); nD <- length(dias)
# Regla 2: filas corregidas -> vale la versión más alta.
setorder(pr, f, ticker, -version)
PARES_DUPLICADOS <- sum(duplicated(pr, by = c("f", "ticker")))
pr <- unique(pr, by = c("f", "ticker"))[, version := NULL]
# Regla 3: ticker -> id vigente (join rodante por la última 'desde' <= fecha, y fecha <= hasta).
setkey(maestro, ticker, desde)
mj <- maestro[pr, on = .(ticker, desde = f), roll = TRUE, .(x.id, x.hasta)]
pr[, `:=`(id = mj$x.id, hasta = mj$x.hasta)]; rm(mj)
pr <- pr[!is.na(id) & f <= hasta][, hasta := NULL]; invisible(gc())
# Regla 4: las filas posteriores a ultimo_dia no cuentan.
pr[, ud := sal$ud[match(id, sal$id)]]
pr <- pr[is.na(ud) | f <= ud][, ud := NULL]
# Regla 5: tipo de cambio = último valor disponible anterior (o del mismo día).
tc_de <- function(fechas) { k <- findInterval(as.integer(fechas), as.integer(tc$f)); out <- rep(NA_real_, length(k)); out[k > 0] <- tc$X[k[k > 0]]; out }
pr[, X := 1]
pr[scl == TRUE, X := tc_de(f)]
# Eventos al id vigente en su fecha: splits multiplican, dividendos suman.
ev[, fj := f]
ev <- maestro[ev, on = .(ticker, desde = fj), roll = TRUE, .(f, tipo, valor, id = x.id, hasta = x.hasta)]
ev <- ev[!is.na(id) & f <= hasta]
evd <- ev[, .(k = prod(valor[tipo == "SPLIT"]), D = sum(valor[tipo == "DIVIDENDO"])), by = .(id, f)]
pr[, `:=`(k = 1, D = 0)]
pr[evd, on = .(id, f), `:=`(k = i.k, D = i.D)]
# Regla 6: retorno en USD entre filas consecutivas del emisor, asignado al día t.
setorder(pr, id, f)
pr[, base := shift(P) / shift(X), by = id]
pr[, `:=`(rpx = (P * k / X) / base - 1, rdv = (D / X) / base)]
pr[, r := rpx + rdv]
pr[, t := match(f, dias)]
ok <- pr[!is.na(r), .(t, id, r, rpx, rdv)]
rm(pr); invisible(gc())
# Salidas: retorno_final el primer día hábil del fondo después de ultimo_dia.
sal[, t := findInterval(as.integer(ud), as.integer(dias)) + 1L]
salv <- sal[t <= nD & !is.na(rfin)]

# Índice de mercado (regla 8): promedio simple de los retornos del día + retornos finales.
agg <- rbind(ok[, .(t, r)], salv[, .(t, r = rfin)])[, .(s = sum(r), n = .N), by = t]
rm_dia <- numeric(nD); rm_dia[agg$t] <- agg$s / agg$n
# Cartera (regla 7): pesos fijos; días sin fila del emisor = 0. Se guarda total, precio y dividendo.
w <- setNames(cart$peso, cart$id)
pc <- rbind(ok[id %in% cart$id], salv[id %in% cart$id, .(t, id, r = rfin, rpx = rfin, rdv = rep(0, .N))])
a <- pc[, .(r = sum(w[id] * r), px = sum(w[id] * rpx), dv = sum(w[id] * rdv)), by = t]
rp_dia <- px_dia <- dv_dia <- numeric(nD)
rp_dia[a$t] <- a$r; px_dia[a$t] <- a$px; dv_dia[a$t] <- a$dv
rm(ok, pc, agg, a); invisible(gc())
msg("Panel listo: ", nD, " días del fondo, desde ", format(dias[1]), " hasta ", format(dias[nD]))

# =============================================================================
# Funciones de riesgo comunes (D4)
# =============================================================================
xlx <- function(n, p) if (n == 0) 0 else n * log(p)          # convención 0 * ln 0 = 0
kupiec <- function(I, alfa) {
  T <- length(I); N <- sum(I); p <- 1 - alfa; ph <- N / T
  LR <- -2 * (xlx(T - N, 1 - p) + xlx(N, p) - xlx(T - N, 1 - ph) - xlx(N, ph))
  c(LR = LR, pv = pchisq(LR, 1, lower.tail = FALSE))
}
christ <- function(I, alfa) {
  a <- I[-length(I)]; b <- I[-1]
  n00 <- sum(a == 0 & b == 0); n01 <- sum(a == 0 & b == 1); n10 <- sum(a == 1 & b == 0); n11 <- sum(a == 1 & b == 1)
  p01 <- if (n00 + n01 > 0) n01 / (n00 + n01) else 0
  p11 <- if (n10 + n11 > 0) n11 / (n10 + n11) else 0
  pi  <- (n01 + n11) / (n00 + n01 + n10 + n11)
  l0 <- xlx(n00 + n10, 1 - pi) + xlx(n01 + n11, pi)
  l1 <- xlx(n00, 1 - p01) + xlx(n01, p01) + xlx(n10, 1 - p11) + xlx(n11, p11)
  LRind <- -2 * (l0 - l1); LRcc <- kupiec(I, alfa)[["LR"]] + LRind
  c(LRind = LRind, pind = pchisq(LRind, 1, lower.tail = FALSE), LRcc = LRcc, pcc = pchisq(LRcc, 2, lower.tail = FALSE))
}

# =============================================================================
# 2. PIEZA D4: riesgo y backtest del VaR (parametros_riesgo.csv)
# =============================================================================
p4 <- read.csv(ruta("parametros_riesgo.csv"), colClasses = c(inicio = "character"))
alfa4 <- p4$alfa; v4 <- as.integer(p4$ventana); z4 <- qnorm(alfa4)
sel <- which(dias >= as.IDate(p4$inicio))
rp <- rp_dia[sel]; rmk <- rm_dia[sel]; L <- -rp; n <- length(L)
q4 <- function(x) unname(quantile(x, alfa4, type = 7))

VAR_HIST <- q4(L); ES_HIST <- mean(L[L >= VAR_HIST])
VAR_NORMAL <- -mean(rp) + sd(rp) * z4
ES_NORMAL  <- -mean(rp) + sd(rp) * dnorm(z4) / (1 - alfa4)
tt <- (v4 + 1):n
vh <- eh <- vn <- numeric(length(tt))
for (j in seq_along(tt)) {
  wv <- L[(tt[j] - v4):(tt[j] - 1)]                       # las v pérdidas ANTERIORES al día t
  vh[j] <- q4(wv); eh[j] <- mean(wv[wv >= vh[j]]); vn[j] <- mean(wv) + sd(wv) * z4
}
Ih <- as.integer(L[tt] > vh)
kh <- kupiec(Ih, alfa4); ch <- christ(Ih, alfa4)
d4 <- c(N_DIAS = n, RET_ACUM = prod(1 + rp) - 1, VAR_HIST = VAR_HIST, ES_HIST = ES_HIST,
        VAR_NORMAL = VAR_NORMAL, ES_NORMAL = ES_NORMAL, BT_INCUMPL_HIST = sum(Ih),
        KUPIEC_PVALOR = kh[["pv"]], CHRIST_PVALOR_CC = ch[["pcc"]], BETA_MERCADO = cov(rp, rmk) / var(rmk))
d4_extra <- c(BT_N_OBS = length(tt), BT_INCUMPL_NORMAL = sum(L[tt] > vn), KUPIEC_PVALOR_NORMAL = kupiec(as.integer(L[tt] > vn), alfa4)[["pv"]], BT_ESPERADOS = length(tt) * (1 - alfa4),
              CHRIST_PVALOR_IND = ch[["pind"]], RET_ACUM_MERCADO = prod(1 + rmk) - 1,
              ES_BT_Z2 = sum(L[tt] * Ih / eh) / (length(tt) * (1 - alfa4)) - 1)
fwrite(data.table(fecha = format(dias[sel][tt]), perdida = L[tt], var_hist = vh, es_hist = eh, var_normal = vn,
                  incumpl_hist = Ih), file.path(SALIDA, "backtest_D4.csv"))
msg("Pieza D4 lista")

# =============================================================================
# 3. PIEZA D5: cobertura con opciones y riesgo de tasas (parametros_D5.csv)
# =============================================================================
p5 <- read.csv(ruta("parametros_D5.csv"), colClasses = c(fecha_valoracion = "character", inicio = "character"))
FV <- as.IDate(p5$fecha_valoracion); V5 <- as.integer(p5$ventana)
LAM5 <- p5$lambda; GA5 <- p5$garch_alfa; GB5 <- p5$garch_beta
S0 <- p5$S0; K <- p5$k_put * p5$S0; TT <- p5$T; H5 <- as.integer(p5$horizonte_dias)
NB <- as.integer(p5$N_binomial); NMC <- as.integer(p5$n_mc); SEED <- as.integer(p5$semilla_mc); SHOCK <- p5$shock_pb / 1e4

# 3a. Curva: cotizaciones válidas -> tasas cero continuas -> NSS por grilla de tau y MCO.
tx <- read.csv(ruta("tasas_mercado.csv"), comment.char = "#", strip.white = TRUE,
               colClasses = c(instrumento = "character", unidad = "character", convencion = "character", estado = "character"))
tx$instrumento <- trimws(tx$instrumento)
tx <- tx[tx$version == ave(tx$version, tx$instrumento, FUN = max), ]       # versión más alta
tx <- tx[!duplicated(tx$instrumento), ]
tx <- tx[tolower(trimws(tx$estado)) == "ok", ]                              # sin stale
y  <- ifelse(abs(tx$tasa) > 0.30, tx$tasa / 100, tx$tasa)                   # escala: % -> fracción
u  <- tolower(trimws(tx$unidad))
m  <- ifelse(grepl("^d", u), tx$plazo / 365, ifelse(grepl("^m", u), tx$plazo / 12, tx$plazo))
cv <- tolower(trimws(tx$convencion))
es_cont <- grepl("cont", cv); es_efec <- grepl("efec", cv); es_sem <- grepl("sem", cv)
if (any(!(es_cont | es_efec | es_sem))) stop("Convención desconocida en tasas_mercado.csv")
zobs <- ifelse(es_cont, y, ifelse(es_efec, log(1 + y), 2 * log(1 + y / 2)))
f1 <- function(m, tau) ifelse(m == 0, 1, (1 - exp(-m / tau)) / (m / tau))
jo <- function(m, tau) ifelse(m == 0, 0, f1(m, tau) - exp(-m / tau))
X_nss <- function(m, t1, t2) cbind(1, f1(m, t1), jo(m, t1), jo(m, t2))
mejor <- list(ssr = Inf)
for (t1 in seq(0.25, 5, by = 0.25)) for (t2 in seq(5.5, 20, by = 0.5)) {
  Xm <- X_nss(m, t1, t2); b <- qr.coef(qr(Xm), zobs); ssr <- sum((zobs - Xm %*% b)^2)
  if (ssr < mejor$ssr) mejor <- list(ssr = ssr, b = b, t1 = t1, t2 = t2)    # en empate gana el primero
}
zc <- function(mm) drop(X_nss(mm, mejor$t1, mejor$t2) %*% unname(mejor$b))
R_T <- zc(TT)

# 3b. Subyacente: la cuota (sin dividendos), solo hasta la fecha de valoración.
s5 <- which(dias >= as.IDate(p5$inicio) & dias <= FV)
rpx <- px_dia[s5]; dv <- dv_dia[s5]; n5 <- length(rpx)
Q_DIV <- log(1 + sum(dv[max(1, n5 - 252 + 1):n5]))
SIG_HIST <- sd(rpx[(n5 - V5 + 1):n5]) * sqrt(252)
s2e <- s2g <- numeric(n5); s2e[V5 + 1] <- s2g[V5 + 1] <- var(rpx[1:V5])
om5 <- (1 - GA5 - GB5) * s2g[V5 + 1]
for (t in (V5 + 2):n5) {
  s2e[t] <- LAM5 * s2e[t - 1] + (1 - LAM5) * rpx[t - 1]^2
  s2g[t] <- om5 + GA5 * rpx[t - 1]^2 + GB5 * s2g[t - 1]
}
SIG_EWMA <- sqrt(252 * (LAM5 * s2e[n5] + (1 - LAM5) * rpx[n5]^2))
s2g_n1 <- om5 + GA5 * rpx[n5]^2 + GB5 * s2g[n5]; sLP <- om5 / (1 - GA5 - GB5)
SIG_GARCH <- sqrt(252 * mean(sLP + (GA5 + GB5)^(0:(H5 - 1)) * (s2g_n1 - sLP)))

# 3c. Opciones (Black-Scholes-Merton con q; sigma GARCH del horizonte).
bs <- function(S, K, r, q, s, T) {
  d1 <- (log(S / K) + (r - q + s^2 / 2) * T) / (s * sqrt(T)); d2 <- d1 - s * sqrt(T)
  list(put  = K * exp(-r * T) * pnorm(-d2) - S * exp(-q * T) * pnorm(-d1),
       call = S * exp(-q * T) * pnorm(d1) - K * exp(-r * T) * pnorm(d2), d1 = d1, d2 = d2)
}
o <- bs(S0, K, R_T, Q_DIV, SIG_GARCH, TT)
PUT_DELTA <- -exp(-Q_DIV * TT) * pnorm(-o$d1)
fc <- function(Kc) bs(S0, Kc, R_T, Q_DIV, SIG_GARCH, TT)$call - o$put
sup <- S0 * 1.5; while (fc(sup) > 0) sup <- sup * 1.5
COLLAR_K <- uniroot(fc, c(S0, sup), tol = 1e-12)$root
dtb <- TT / NB; uu <- exp(SIG_GARCH * sqrt(dtb)); pb <- (exp((R_T - Q_DIV) * dtb) - 1 / uu) / (uu - 1 / uu); j <- 0:NB
BIN_PUT <- exp(-R_T * TT) * sum(dbinom(j, NB, pb) * pmax(K - S0 * uu^(2 * j - NB), 0))
set.seed(SEED); Z <- rnorm(NMC / 2)
dr <- (R_T - Q_DIV - SIG_GARCH^2 / 2) * TT; vo <- SIG_GARCH * sqrt(TT)
pp <- (pmax(K - S0 * exp(dr + vo * Z), 0) + pmax(K - S0 * exp(dr - vo * Z), 0)) / 2
MC_PUT <- exp(-R_T * TT) * mean(pp); MC_SE <- exp(-R_T * TT) * sd(pp) / sqrt(NMC / 2)

# 3d. Bonos vigentes: flujos hacia atrás desde el vencimiento, valor con la curva NSS.
bon <- read.csv(ruta("bonos_fondo.csv"), strip.white = TRUE, colClasses = c(bono = "character", vencimiento = "character"))
bon$venc <- as.Date(bon$vencimiento)
bon <- bon[bon$venc > as.Date(FV), ]
mas_meses <- function(d, k) {
  lt <- as.POSIXlt(d); mm <- lt$year * 12 + lt$mon + k
  ini <- as.Date(sprintf("%d-%02d-01", mm %/% 12 + 1900, mm %% 12 + 1))
  fin <- as.Date(sprintf("%d-%02d-01", (mm + 1) %/% 12 + 1900, (mm + 1) %% 12 + 1)) - 1
  pmin(ini + lt$mday - 1, fin)
}
flujos <- do.call(rbind, lapply(seq_len(nrow(bon)), function(i) {
  b <- bon[i, ]; paso <- 12 / b$frecuencia
  nmax <- ceiling(as.numeric(b$venc - as.Date(FV)) / 365 * b$frecuencia) + 2
  fch <- sort(unique(mas_meses(b$venc, -paso * (0:nmax)))); fch <- fch[fch > as.Date(FV)]
  cf <- rep(b$nominal_usd_mm * b$cupon_anual_pct / 100 / b$frecuencia, length(fch))
  cf[length(cf)] <- cf[length(cf)] + b$nominal_usd_mm
  data.frame(bono = b$bono, t = as.numeric(fch - as.Date(FV)) / 365, cf = cf)
}))
valor <- function(h) sum(flujos$cf * exp(-(zc(flujos$t) + h) * flujos$t))
h <- 1e-4; V0 <- valor(0); Vu <- valor(h); Vd <- valor(-h)
DUR <- (Vd - Vu) / (2 * V0 * h); CONV <- (Vu + Vd - 2 * V0) / (V0 * h^2)
d5 <- c(R_T = R_T, Q_DIVIDENDOS = Q_DIV, SIGMA_HIST = SIG_HIST, BS_PUT = o$put, PUT_DELTA = PUT_DELTA,
        COLLAR_K_CALL = COLLAR_K, VALOR_BONOS = V0, DURACION_MOD = DUR, CONVEXIDAD = CONV,
        CAMBIO_SHOCK_REAL = valor(SHOCK) / V0 - 1)
d5_extra <- c(NSS_TAU1 = mejor$t1, NSS_TAU2 = mejor$t2, NSS_RMSE_PB = sqrt(mejor$ssr / length(zobs)) * 1e4,
              N_DIAS_HIST = n5, SIGMA_EWMA = SIG_EWMA, SIGMA_GARCH_T = SIG_GARCH, BS_CALL = o$call,
              PARIDAD = o$call - o$put - (S0 * exp(-Q_DIV * TT) - K * exp(-R_T * TT)), BIN_PUT = BIN_PUT,
              MC_PUT = MC_PUT, MC_SE = MC_SE, PROB_EJERCICIO = pnorm(-o$d2),
              BS_PUT_SIGMA_HIST = bs(S0, K, R_T, Q_DIV, SIG_HIST, TT)$put,
              PERDIDA_MAX_CUBIERTA = (S0 - K + o$put * exp(R_T * TT)) / S0, N_BONOS_VIGENTES = nrow(bon),
              DV01 = (Vd - Vu) / 2, CAMBIO_SHOCK_DURACION = -DUR * SHOCK,
              CAMBIO_SHOCK_DUR_CONV = -DUR * SHOCK + 0.5 * CONV * SHOCK^2)
msg("Pieza D5 lista")

# =============================================================================
# 4. PIEZA D6: habilidad o suerte (Newey-West) y modelos de volatilidad (parametros_D6.csv)
# =============================================================================
p6 <- read.csv(ruta("parametros_D6.csv"), colClasses = c(inicio = "character", fin_estimacion = "character"))
alfa6 <- p6$alfa; v6 <- as.integer(p6$ventana); lam6 <- p6$lambda

# 4a. Tasa libre de riesgo (regla B): DTB3 en % anual; "." = sin dato; última cotización válida <= fecha.
tb <- fread(ruta("tbill_3m.csv"), colClasses = "character")
setnames(tb, c("fecha", "tasa"))
FILAS_TBILL <- nrow(tb)
tb[, `:=`(fecha = trimws(fecha), tasa = suppressWarnings(as.numeric(gsub(",", ".", trimws(tasa)))))]
TBILL_FALTANTES <- sum(is.na(tb$tasa))
# Fecha: mm/dd/aaaa (formato del proveedor) o aaaa-mm-dd.
tb[, f := if (all(grepl("^\\d{4}-", fecha))) as.IDate(fecha) else as.IDate(fecha, format = "%m/%d/%Y")]
tb <- tb[!is.na(f) & !is.na(tasa)][order(f)]
tb <- unique(tb, by = "f", fromLast = TRUE)
s6 <- which(dias >= as.IDate(p6$inicio)); f6 <- dias[s6]
k6 <- findInterval(as.integer(f6), as.integer(tb$f))
dtb3 <- ifelse(k6 > 0, tb$tasa[pmax(k6, 1)], NA_real_)
if (anyNA(dtb3)) stop("Hay días del fondo sin ninguna cotización previa de la letra del Tesoro")
DIAS_FONDO_SIN_TBILL <- sum(!(f6 %in% tb$f))
rf <- dtb3 / 100 / 252
r6 <- rp_dia[s6]; m6 <- rm_dia[s6]
dm <- f6 <= as.IDate(p6$fin_estimacion); fm <- !dm
n6 <- sum(dm); e <- (r6 - rf)[dm]; em <- (m6 - rf)[dm]
RF_PROMEDIO_PCT <- mean(dtb3[dm])

# 4b. ¿Habilidad o suerte? (regla C, dentro de muestra)
L6 <- floor(4 * (n6 / 100)^(2 / 9))
wB <- 1 - (1:L6) / (L6 + 1)                                    # pesos de Bartlett
eb <- mean(e)
T_CLASICO <- eb / (sd(e) / sqrt(n6))
gam <- function(x, j) sum((x[(j + 1):length(x)] - mean(x)) * (x[1:(length(x) - j)] - mean(x))) / length(x)
Vh <- gam(e, 0) + 2 * sum(wB * sapply(1:L6, function(j) gam(e, j)))
T_NW <- eb / sqrt(Vh / n6)
X <- cbind(1, em); XtXi <- solve(crossprod(X)); bh <- unname(drop(XtXi %*% crossprod(X, e))); u <- drop(e - X %*% bh)
se_cl <- unname(sqrt(diag(sum(u^2) / (n6 - 2) * XtXi)))
S <- crossprod(X * u)                                          # sum u_t^2 x_t x_t'
for (j in 1:L6) {
  A <- crossprod(X[(j + 1):n6, , drop = FALSE] * u[(j + 1):n6], X[1:(n6 - j), , drop = FALSE] * u[1:(n6 - j)])
  S <- S + wB[j] * (A + t(A))
}
se_nw <- unname(sqrt(diag(XtXi %*% S %*% XtXi)))

# 4c. GARCH(1,1) estimado por grilla (regla D), sobre r_t con media cero y varianza objetivo.
rd <- r6[dm]; s0 <- var(rd)
var_rec <- function(r, a, b, s0, om = (1 - a - b) * s0) {     # sigma2_1 = s0; sigma2_t = om + a r_{t-1}^2 + b sigma2_{t-1}
  h <- numeric(length(r) + 1); h[1] <- s0
  for (t in seq_along(r)) h[t + 1] <- om + a * r[t]^2 + b * h[t]
  h                                                             # h[t] = pronóstico del día t; h[n+1] = día siguiente
}
logver <- function(r, h) -0.5 * sum(log(2 * pi) + log(h) + r^2 / h)
best <- list(l = -Inf)
for (a in seq(1, 30) / 100) for (b in seq(50, 98) / 100) {
  if (a + b >= 0.995) next
  l <- logver(rd, var_rec(rd, a, b, s0)[1:n6])
  if (l > best$l) best <- list(l = l, a = a, b = b)             # estricto: en empate gana el primero
}
ga6 <- best$a; gb6 <- best$b
LOGVER_D4 <- logver(rd, var_rec(rd, p6$garch_alfa_d4, p6$garch_beta_d4, s0)[1:n6])
LOGVER_RM <- logver(rd, var_rec(rd, 1 - lam6, lam6, s0, om = 0)[1:n6])

# 4d. Validación fuera de muestra (regla E): pronósticos con información hasta t-1.
N6 <- length(r6)
hG <- var_rec(r6, ga6, gb6, s0)                                # parte el primer día de la muestra con s0
hR <- var_rec(r6, 1 - lam6, lam6, s0, om = 0)
tf <- which(fm)
hH <- sapply(tf, function(t) var(r6[(t - v6):(t - 1)]))
ql <- function(h, r) mean(log(h) + r^2 / h)
QL <- c(ql(hH, r6[tf]), ql(hR[tf], r6[tf]), ql(hG[tf], r6[tf]))
I6 <- as.integer(-r6[tf] > qnorm(alfa6) * sqrt(hG[tf]))
d6 <- c(T_CLASICO = T_CLASICO, T_NW = T_NW, ALFA_ANUAL = 252 * bh[1], T_ALFA_NW = bh[1] / se_nw[1],
        GARCH_ALFA = ga6, GARCH_BETA = gb6, QLIKE_HIST = QL[1], QLIKE_EWMA = QL[2], QLIKE_GARCH = QL[3],
        MEJOR_MODELO = which.min(QL))
d6_completo <- c(N_IS = n6, MEDIA_EXCESO = eb, T_CLASICO = T_CLASICO, NW_LAGS = L6, T_NW = T_NW,
        ALFA_ANUAL = 252 * bh[1], BETA = bh[2], T_ALFA_CLASICO = bh[1] / se_cl[1], T_ALFA_NW = bh[1] / se_nw[1],
        T_BETA_NW = bh[2] / se_nw[2], GARCH_ALFA = ga6, GARCH_BETA = gb6, GARCH_PERSISTENCIA = ga6 + gb6,
        GARCH_VIDA_MEDIA = log(0.5) / log(ga6 + gb6), GARCH_LOGVER = best$l, LOGVER_D4 = LOGVER_D4,
        LOGVER_RM = LOGVER_RM, N_OOS = length(tf), QLIKE_HIST = QL[1], QLIKE_EWMA = QL[2], QLIKE_GARCH = QL[3],
        MEJOR_MODELO = which.min(QL), INCUMPL_GARCH_OOS = sum(I6),
        KUPIEC_PVALOR_GARCH_OOS = kupiec(I6, alfa6)[["pv"]], VOL_GARCH_SIGUIENTE = sqrt(252 * hG[N6 + 1]))
calidad_d6 <- c(FILAS_TBILL = FILAS_TBILL, TBILL_FALTANTES = TBILL_FALTANTES,
                DIAS_FONDO_SIN_TBILL = DIAS_FONDO_SIN_TBILL, RF_PROMEDIO_PCT = RF_PROMEDIO_PCT)
msg("Pieza D6 lista")

# =============================================================================
# 5. ESCRIBIR
# =============================================================================
esc <- function(v, archivo) fwrite(data.table(metrica = names(v), valor = sprintf("%.15g", unname(v))),
                                   file.path(SALIDA, archivo), quote = FALSE)
res <- c(d4, d5, d6)
esc(res, "resultados_E3.csv")
esc(c(d4, d4_extra), "resultados_D4.csv"); esc(c(d5, d5_extra), "resultados_D5.csv")
esc(d6_completo, "resultados_D6.csv"); esc(calidad_d6, "calidad_D6.csv")
msg("Listo: ", file.path(SALIDA, "resultados_E3.csv"))
