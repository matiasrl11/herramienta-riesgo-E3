# Herramienta de riesgo de una cartera regional (E3, Programación en Finanzas, UAI)

Autor: Matías Rodríguez L. · Curso FIN443, Magíster en Finanzas UAI, 2026

## Qué preguntas responde

Con un solo comando, la herramienta lee los datos crudos de dos bolsas (Santiago y Nueva York), arma la cartera de un RUT y responde las preguntas de un comité de inversiones:

1. **Riesgo (pieza D4).** ¿Cuánto puede perder la cartera en un día (VaR y ES, histórico y normal)? ¿El VaR histórico pasa el backtest (Kupiec y Christoffersen)? ¿Cuánto se mueve con el mercado (beta)?
2. **Cobertura y tasas (pieza D5).** ¿Cuánto cuesta proteger la cartera con una put y con un collar de costo cero? ¿Cuánto vale la cartera de bonos y cuánto pierde si las tasas suben (duración, convexidad, shock)?
3. **Habilidad o suerte (pieza D6).** ¿El retorno sobre la tasa libre de riesgo y el alfa son significativos con errores estándar de Newey–West? ¿Qué modelo de volatilidad (histórica, RiskMetrics o GARCH estimado) pronostica mejor fuera de muestra?

## Cómo instalar lo que necesita

- R 4.x (probado con R 4.3 en Linux y R 4.6 en Windows).
- El paquete `data.table`:

```r
install.packages("data.table")
```

No usa otros paquetes.

## El comando

Desde la carpeta del repositorio:

```
Rscript herramienta_E3.R <carpeta_datos> <RUT> <carpeta_salida>
```

Ejemplo:

```
Rscript herramienta_E3.R ../base_E3 21030579-3 salida
```

Funciona con cualquier RUT de `carteras_E3.csv`; si el RUT no está, se detiene con un mensaje claro. Con la base del examen tarda unos 5 a 10 segundos.

## Dónde poner los datos y qué produce

`<carpeta_datos>` debe contener los 13 archivos de la base, con sus nombres originales (los datos **no** están en este repositorio):

| Archivos | Pieza |
|---|---|
| `maestro_emisores.csv`, `precios_SCL.csv`, `precios_NYC.csv`, `tipo_cambio.csv`, `eventos_corporativos.csv`, `salidas_de_bolsa.csv`, `parametros_riesgo.csv` | D4 |
| `tasas_mercado.csv`, `bonos_fondo.csv`, `parametros_D5.csv` | D5 |
| `tbill_3m.csv`, `parametros_D6.csv` | D6 |
| `carteras_E3.csv` | cartera de cada RUT |

La herramienta solo lee esa carpeta (no la modifica) y escribe en `<carpeta_salida>` (la crea si no existe):

| Archivo | Contenido |
|---|---|
| `resultados_E3.csv` | Las 30 métricas del examen (`metrica,valor`), en fracción y con punto decimal |
| `resultados_D4.csv` | Las 10 métricas D4 + incumplimientos del VaR normal, Z2 del ES y retorno del mercado |
| `backtest_D4.csv` | El backtest día a día (pérdida, VaR, ES e incumplimientos) |
| `resultados_D5.csv` | Las 10 métricas D5 + curva NSS, las tres σ, binomial, Monte Carlo, paridad y DV01 |
| `resultados_D6.csv`, `calidad_D6.csv` | Las 25 métricas y los 4 indicadores de calidad del D6 |

## Cómo funciona (el recorrido)

1. **Datos crudos → retornos** (reglas del D4): días del fondo = fechas de cualquiera de las dos bolsas; filas corregidas (vale la versión más alta); ticker → id según vigencia; salidas de bolsa (retorno final el día hábil siguiente, después caja); tipo de cambio con huecos (último valor anterior); splits y dividendos. Resultado: retorno total diario en USD de la cartera (pesos fijos) y el índice de mercado equiponderado con todos los emisores. El retorno se separa en precio + dividendo, porque el D5 usa solo el de precio.
2. **Riesgo (D4):** VaR/ES histórico y normal con toda la muestra; backtest con ventana rodante de las `ventana` pérdidas anteriores; Kupiec y Christoffersen.
3. **Cobertura y tasas (D5):** limpieza de `tasas_mercado.csv` (versiones, `stale`, % vs fracción, días/meses/años, convenciones) → curva Nelson–Siegel–Svensson por grilla → r = z(T). Cuota sin dividendos hasta la fecha de valoración → q, σ histórica, σ EWMA y σ GARCH del horizonte → Black–Scholes con dividendos, delta y collar de costo cero. Bonos vigentes → valor, duración, convexidad y shock de tasas.
4. **Habilidad (D6):** T-bill con la última cotización válida (las filas con "." no tienen dato) → excesos → t clásico y de Newey–West (Bartlett, L = ⌊4(n/100)^(2/9)⌋), alfa y beta con errores estándar HAC. GARCH(1,1) por grilla con varianza objetivo dentro de muestra y validación fuera de muestra con QLIKE.

## Cómo la verifiqué

1. **Contrato del profesor:** `Rscript probar_mi_E3.R "Rscript herramienta_E3.R" ../base_E3 21030579-3` → 15/15 [OK]. También con otro RUT (21589005-8).
2. **Segunda vía independiente:** `verificaciones/segunda_via.py` recalcula las 30 métricas en Python (pandas, scipy y `statsmodels` para Newey–West). Diferencia relativa máxima con la herramienta: 6·10⁻¹⁰ (convexidad); el resto, 0 o del orden de 10⁻¹⁴. Probado con dos RUT.
3. **Ejemplos a mano de las láminas:** `Rscript verificaciones/verificar_formulas.R` (Newey–West de seis días = 0,782; GARCH de dos días = 1,30 y 1,255; QLIKE 4 y 2,69; Black–Scholes y paridad; Kupiec = 0 cuando los incumplimientos son los esperados).
4. **Filas desordenadas:** con los archivos de precios, eventos, tipo de cambio y T-bill barajados, `resultados_E3.csv` es idéntico.
5. **Todas las carteras:** corre sin error con los 60 RUT de `carteras_E3.csv`.
6. **Programas anteriores:** las piezas D4 y D5 son mi código de los desafíos 4 y 5 (que pasaron sus pruebas de contrato), unidos con un solo lector de datos.

## Limitaciones

- **Tasas en %:** una tasa de `tasas_mercado.csv` mayor que 0,30 se interpreta como porcentaje. Una tasa de 0,2 % escrita como "0,2" se leería mal.
- **Fechas y formatos:** supone los formatos de los desafíos (Santiago `dd/mm/aaaa` con coma decimal; Nueva York `aaaa-mm-dd`; tipo de cambio `dd-mm-aaaa`; T-bill `mm/dd/aaaa` o `aaaa-mm-dd`).
- **Modelos:** Black–Scholes supone retornos lognormales (la cartera tiene colas gruesas); el GARCH se estima en una grilla y puede quedar en un borde (con mi cartera, α = 0,01, el borde inferior); los bonos se descuentan con la curva del Tesoro sin spread de crédito y solo con shocks paralelos.
- **Memoria:** carga los precios completos en memoria; con la base del examen (~1 millón de filas) no es problema, pero con 17 millones de filas (D4) necesita varios GB.

## Uso de IA

La herramienta se construyó con Claude (Anthropic). Detalle de prompts y de lo que verifiqué de cada respuesta en `prompts_E3.md`. Resumen:

- **Con IA:** unir los programas del D4 y el D5 en un solo lector con argumentos de línea de comandos; escribir la pieza D6 desde el enunciado; la segunda vía en Python; este LEEME.
- **Verificado por mí:** cada cifra contra la segunda vía, el contrato del profesor, los ejemplos a mano de las láminas y la prueba con filas desordenadas. No partí de ninguna pauta comentada.
