# Prompts principales del E3 (Parte B) y qué verifiqué de cada respuesta

Herramienta de IA: Claude (Anthropic), en un proyecto de claude.ai con los enunciados del D4, D5, D6 y E3, mis programas del D4 y el D5 y la base del examen. Fecha: lunes 7 de diciembre de 2026.

## Prompt 1: leer el examen y planificar

> "Te acabo de subir todo lo que hay que hacer para el examen. Todo esto estaba en la carpeta base E3 y el resto venían aparte, empecemos."

**Respuesta de la IA:** leyó el enunciado del E3 y `probar_mi_E3.R`, y detectó que en el proyecto no estaba el enunciado del D6. Me pidió subirlo en vez de adivinar las definiciones.
**Qué verifiqué:** que mi RUT (21030579-3) estuviera en `carteras_E3.csv` con 20 emisores que suman 1, y que los archivos de la base fueran los del examen (fecha de subida y nombres).

## Prompt 2: unir el D4 y el D5 en una herramienta con argumentos

> "Arma `herramienta_E3.R` con el contrato `Rscript herramienta_E3.R <carpeta_datos> <RUT> <carpeta_salida>`, reutilizando mi `desafio4.R` y mi `desafio5.R`: un solo lector de datos crudos para las dos piezas, la cartera tomada de `carteras_E3.csv` y sin rutas fijas."

**Qué verifiqué:**
- Las 10 métricas D4 y las 10 D5 contra una segunda implementación independiente en Python (`verificaciones/segunda_via.py`): diferencia relativa máxima 6·10⁻¹⁰.
- Que el D5 use solo la información hasta la fecha de valoración (los retornos se cortan en `fecha_valoracion`) y el retorno de **precio** (sin dividendo) para las σ, mientras que el D4 usa el retorno total.
- El contrato con `probar_mi_E3.R`: 15/15 [OK].

## Prompt 3: la pieza D6 desde el enunciado

> "Aquí está el enunciado del Desafío 6. Completa las 10 métricas D6 (y las 25 del desafío en un archivo aparte) siguiendo exactamente las reglas B a E."

**Qué verifiqué:**
- Newey–West con el ejemplo de seis días de la Clase 5b (EE = 0,782) y contra `statsmodels` (HAC, mismos rezagos, sin corrección): igual.
- GARCH con el ejemplo de dos días (1,30 y 1,255) y la grilla completa recalculada en Python: mismo α y β.
- Que el pronóstico del día t solo use datos hasta t − 1 (la recursión guarda en `h[t]` la varianza con información hasta el día anterior).
- `tbill_3m.csv`: 3.692 filas, 148 con "." (sin dato), fechas `mm/dd/aaaa` y desordenadas; 177 días del fondo sin cotización ese mismo día, donde se usa la última válida.

## Errores que encontré en lo que propuso la IA

1. **Nombres que se cuelan en la salida.** En la primera versión del D6, `resultados_D6.csv` mostraba `BETA.em` y `T_BETA_NW.em` en vez de `BETA` y `T_BETA_NW`, porque R arrastraba el nombre de la columna de la regresión. Lo vi al leer el archivo de salida y se corrigió con `unname()`. En `resultados_E3.csv` habría roto el contrato de nombres.
2. **Formato de los números.** La IA escribía los valores con `format()` sobre todo el vector, que fuerza a todas las cifras el mismo número de decimales (N_DIAS saldría como "2616.00000000000"). Se cambió por `sprintf("%.15g")`, número por número.
3. **(Del D5, que reutilicé)** En el D5 la IA armaba los retornos finales de las salidas de bolsa con `rdv = 0` dentro de `data.table`, que fallaba cuando ningún emisor de la cartera salía de bolsa; se cambió por `rep(0, .N)`.

## Prompt 4: LEEME, memo y guion del video

> "Escribe el LEEME.md con lo que pide el enunciado, el memo de una página para el comité con mis cifras y un guion para el video de 5 minutos."

**Qué verifiqué:** que cada cifra del memo sea igual a la de `resultados_E3.csv` y a los archivos de cada pieza (los copié desde las salidas, no a mano) y que el comando del LEEME funcione tal como está escrito, en una carpeta limpia.
