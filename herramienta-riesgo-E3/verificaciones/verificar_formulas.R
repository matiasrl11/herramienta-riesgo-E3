# Verificaciones a mano de las fórmulas de la herramienta (ejemplos de las láminas del curso).
# Uso: Rscript verificaciones/verificar_formulas.R   (no necesita datos)
ok <- function(c, m) cat(if (isTRUE(c)) "[OK]   " else "[FALLA]", m, "\n")

# 1. Newey-West, ejemplo de seis días de la Clase 5b: con L = 1 el error estándar debe dar 0,782.
e <- c(2, 3, 4, 3, 1, -1); n <- length(e)
gam <- function(x, j) sum((x[(j + 1):length(x)] - mean(x)) * (x[1:(length(x) - j)] - mean(x))) / length(x)
L <- 1; V <- gam(e, 0) + 2 * sum((1 - (1:L) / (L + 1)) * sapply(1:L, function(j) gam(e, j)))
ok(abs(sqrt(V / n) - 0.782) < 5e-4, sprintf("Newey-West seis días: EE = %.3f (lámina: 0,782)", sqrt(V / n)))
ok(abs(mean(e) / (sd(e) / sqrt(n)) - 2.74) < 5e-3, sprintf("t clásico seis días = %.2f (lámina: 2,74)", mean(e) / (sd(e) / sqrt(n))))

# 2. GARCH(1,1), ejemplo de dos días: alfa 0,10, beta 0,85, varianza objetivo 1, retornos 2 y -1.
a <- 0.10; b <- 0.85; s0 <- 1; r <- c(2, -1); h <- s0
for (x in r) h <- c(h, (1 - a - b) * s0 + a * x^2 + b * h[length(h)])
ok(isTRUE(all.equal(h[2:3], c(1.30, 1.255))), sprintf("GARCH dos días: %.3f y %.3f (lámina: 1,30 y 1,255)", h[2], h[3]))

# 3. QLIKE, ejemplo de la lámina: r^2 = 4; h = 1 cuesta 4 y h = 2 cuesta 2,69.
ok(abs(log(1) + 4 / 1 - 4) < 1e-12 && abs(log(2) + 4 / 2 - 2.69) < 5e-3, "QLIKE: 4 y 2,69")

# 4. Black-Scholes: paridad put-call con dividendos y un caso conocido (S=K=100, r=5 %, q=0, sigma=20 %, T=1).
bs <- function(S, K, r, q, s, T) {
  d1 <- (log(S / K) + (r - q + s^2 / 2) * T) / (s * sqrt(T)); d2 <- d1 - s * sqrt(T)
  c(put = K * exp(-r * T) * pnorm(-d2) - S * exp(-q * T) * pnorm(-d1), call = S * exp(-q * T) * pnorm(d1) - K * exp(-r * T) * pnorm(d2))
}
o <- bs(100, 100, 0.05, 0, 0.2, 1)
ok(abs(o[["call"]] - 10.4506) < 1e-4 && abs(o[["put"]] - 5.5735) < 1e-4, sprintf("Black-Scholes: call %.4f, put %.4f (Hull: 10,45 y 5,57)", o[["call"]], o[["put"]]))
o <- bs(100, 97, 0.049, 0.012, 0.15, 0.5)
ok(abs(o[["call"]] - o[["put"]] - (100 * exp(-0.012 * 0.5) - 97 * exp(-0.049 * 0.5))) < 1e-12, "paridad put-call con dividendos")

# 5. Kupiec: con N = T(1 - alfa) exacto, LR = 0 y p-valor = 1.
p <- 0.025; T <- 2000; N <- 50; ph <- N / T
LR <- -2 * ((T - N) * log(1 - p) + N * log(p) - (T - N) * log(1 - ph) - N * log(ph))
ok(abs(LR) < 1e-9, "Kupiec: incumplimientos iguales a los esperados -> LR = 0")
