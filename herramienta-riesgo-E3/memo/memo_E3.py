# Genera memo_E3.pdf (una página) con las cifras de resultados_E3.csv y de las salidas de cada pieza.
# Uso: python memo/memo_E3.py <carpeta_salida_de_la_herramienta> <archivo_pdf>
import sys, csv
from reportlab.lib.pagesizes import A4
from reportlab.lib.units import cm
from reportlab.lib import colors
from reportlab.lib.styles import ParagraphStyle
from reportlab.platypus import SimpleDocTemplate, Paragraph, Table, TableStyle, Spacer
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.lib.fonts import addMapping

SAL, PDF = sys.argv[1], sys.argv[2]
v = {}
for f in ["resultados_D4.csv", "resultados_D5.csv", "resultados_D6.csv"]:
    for row in csv.DictReader(open(f"{SAL}/{f}")): v[row["metrica"]] = float(row["valor"])
fmt = lambda x, d=2: f"{x:,.{d}f}".replace(",", "X").replace(".", ",").replace("X", ".")
pct = lambda x, d=2: fmt(100 * x, d) + " %"

D = "/usr/share/fonts/truetype/dejavu/"
pdfmetrics.registerFont(TTFont("F", D + "DejaVuSansCondensed.ttf")); pdfmetrics.registerFont(TTFont("FB", D + "DejaVuSansCondensed-Bold.ttf"))
addMapping("F", 0, 0, "F"); addMapping("F", 1, 0, "FB"); addMapping("F", 0, 1, "F"); addMapping("F", 1, 1, "FB")
AZ = colors.HexColor("#1F3A5F")
T = ParagraphStyle("T", fontName="FB", fontSize=13, leading=16, textColor=AZ)
SUB = ParagraphStyle("S", fontName="F", fontSize=7.6, leading=9.4, textColor=colors.HexColor("#555555"))
H = ParagraphStyle("H", fontName="FB", fontSize=9.6, leading=11.6, textColor=AZ, spaceBefore=5, spaceAfter=1.5)
B = ParagraphStyle("B", fontName="F", fontSize=8.6, leading=10.7, spaceAfter=2.5)
C = ParagraphStyle("C", fontName="F", fontSize=7.8, leading=9.4); CB = ParagraphStyle("CB", parent=C, fontName="FB", textColor=colors.white)

def tabla(rows, widths):
    t = Table([[Paragraph(x, CB) for x in rows[0]]] + [[Paragraph(x, C) for x in r] for r in rows[1:]], colWidths=[w * cm for w in widths])
    t.setStyle(TableStyle([("BACKGROUND", (0, 0), (-1, 0), AZ), ("ROWBACKGROUNDS", (0, 1), (-1, -1), [colors.white, colors.HexColor("#EEF2F7")]),
                           ("GRID", (0, 0), (-1, -1), 0.3, colors.HexColor("#B8C2CF")), ("VALIGN", (0, 0), (-1, -1), "TOP"),
                           ("TOPPADDING", (0, 0), (-1, -1), 1.3), ("BOTTOMPADDING", (0, 0), (-1, -1), 1.3),
                           ("LEFTPADDING", (0, 0), (-1, -1), 3), ("RIGHTPADDING", (0, 0), (-1, -1), 3)]))
    return t

anual = (1 + v["RET_ACUM"]) ** (252 / v["N_DIAS"]) - 1
semestre = (1 + anual) ** 0.5 - 1
esperados = v["BT_ESPERADOS"]
s = [Paragraph("Memo al Comité de Inversiones: riesgo, cobertura y desempeño de la cartera", T),
     Paragraph(f"Matías Rodríguez L. · RUT 21030579-3 · Examen E3, Parte B · 7-12-2026 · Cifras de <i>herramienta_E3.R</i> con la base del examen "
               f"({int(v['N_DIAS'])} días desde el 01-06-2015; cartera de 20 emisores, retorno acumulado {pct(v['RET_ACUM'], 0)}, ≈ {pct(anual, 1)} anual)", SUB),
     Spacer(1, 2)]

s.append(Paragraph("1. ¿Cuánto podemos perder en un día y qué VaR usar?", H))
s.append(Paragraph(f"Con 97,5 % de confianza, la cartera no debería perder más de <b>{pct(v['VAR_HIST'])} en un día</b> (VaR histórico); "
                   f"en el 2,5 % de los peores días la pérdida promedio es <b>{pct(v['ES_HIST'])}</b> (ES). Por cada USD 100 MM: VaR USD {fmt(100*v['VAR_HIST'])} MM.", B))
s.append(tabla([["Modelo", "VaR", "ES", f"Incumplimientos ({int(v['BT_N_OBS'])} días; esperados {fmt(esperados, 1)})", "Kupiec p", "Christoffersen p (cc)"],
                ["Histórico", pct(v["VAR_HIST"]), pct(v["ES_HIST"]), str(int(v["BT_INCUMPL_HIST"])), fmt(v["KUPIEC_PVALOR"]), fmt(v["CHRIST_PVALOR_CC"])],
                ["Normal", pct(v["VAR_NORMAL"]), pct(v["ES_NORMAL"]), str(int(v["BT_INCUMPL_NORMAL"])), fmt(v["KUPIEC_PVALOR_NORMAL"]), "—"]],
               [2.0, 1.6, 1.6, 5.6, 1.8, 3.2]))
s.append(Spacer(1, 2))
s.append(Paragraph(f"<b>Recomiendo el VaR histórico.</b> Los dos modelos pasan Kupiec, pero el histórico no supone normalidad y la cartera tiene colas gruesas: "
                   f"su ES histórico ({pct(v['ES_HIST'])}) supera al normal ({pct(v['ES_NORMAL'])}). Además pasa Christoffersen (los incumplimientos no llegan agrupados) "
                   f"y la validación del punto 3 confirma que la volatilidad histórica es la que mejor pronostica. Cuidado: Z2 = {fmt(v['ES_BT_Z2'])} &gt; 0, "
                   f"así que el ES histórico subestima algo la cola; el límite de pérdida debería fijarse con el ES, no solo con el VaR.", B))

s.append(Paragraph("2. ¿Cubrimos la cartera? ¿Y el riesgo de tasas de los bonos?", H))
s.append(Paragraph(f"A seis meses, con strike 97 sobre una cuota de 100 (r = {pct(v['R_T'])}, q = {pct(v['Q_DIVIDENDOS'])}, σ GARCH = {pct(v['SIGMA_GARCH_T'], 1)}): "
                   f"la <b>put cuesta {fmt(v['BS_PUT'])}</b> por cada 100 (delta {fmt(v['PUT_DELTA'])}) y deja una pérdida máxima de {pct(v['PERDIDA_MAX_CUBIERTA'])} "
                   f"incluida la prima. El <b>collar de costo cero</b> (comprar la put 97 y vender una call {fmt(v['COLLAR_K_CALL'])}) limita la pérdida a 3 % sin pagar nada, "
                   f"pero renuncia a lo que la cartera suba sobre {pct(v['COLLAR_K_CALL']/100-1, 1)} en el semestre: ese es su costo, de oportunidad. "
                   f"<b>Recomiendo el collar.</b> La put es cara: cuesta {pct(v['BS_PUT']/100, 1)}, cerca de un tercio de lo que la cartera rinde en un semestre típico (≈ {pct(semestre, 1)}). "
                   f"Además su precio depende de la σ que se crea: con la σ histórica ({pct(v['SIGMA_HIST'], 1)}), que es la que mejor pronostica, costaría {fmt(v['BS_PUT_SIGMA_HIST'])}. "
                   f"En el collar ese error se compensa en buena parte, porque la σ mueve en la misma dirección el precio de la put comprada y el de la call vendida. "
                   f"Si el comité no quiere renunciar al alza, la alternativa es no cubrir, porque la cartera se mueve como el mercado (beta {fmt(v['BETA_MERCADO'])}).", B))
s.append(Paragraph(f"<b>Bonos:</b> {int(v['N_BONOS_VIGENTES'])} bonos vigentes valen USD {fmt(v['VALOR_BONOS'])} MM, con duración modificada {fmt(v['DURACION_MOD'])} y convexidad {fmt(v['CONVEXIDAD'], 1)}. "
                   f"<b>Si las tasas suben 100 pb, la cartera de bonos pierde {pct(-v['CAMBIO_SHOCK_REAL'])}, unos USD {fmt(-v['CAMBIO_SHOCK_REAL']*v['VALOR_BONOS'])} MM</b> "
                   f"(la duración sola diría {pct(-v['CAMBIO_SHOCK_DURACION'])}; la convexidad amortigua la caída). Cada punto base cuesta ≈ USD {fmt(v['DV01']*1e6, 0)} (DV01).", B))

s.append(Paragraph("3. ¿Habilidad o suerte? ¿Qué modelo de volatilidad pronostica mejor?", H))
s.append(tabla([["Dentro de muestra (" + str(int(v['N_IS'])) + " días, hasta 30-09-2022)", "Cifra", "t clásico", f"t Newey–West (L = {int(v['NW_LAGS'])})", "Conclusión al 5 %"],
                ["Exceso de retorno sobre la letra del Tesoro", f"{pct(v['MEDIA_EXCESO'], 3)} diario", fmt(v["T_CLASICO"]), fmt(v["T_NW"]), "Significativo"],
                ["Alfa contra el mercado (anual)", pct(v["ALFA_ANUAL"]), fmt(v["T_ALFA_CLASICO"]), fmt(v["T_ALFA_NW"]), "No significativo"],
                ["Beta", fmt(v["BETA"]), "—", fmt(v["T_BETA_NW"], 1), "Significativa"]],
               [6.2, 2.4, 1.7, 3.0, 2.5]))
s.append(Spacer(1, 2))
s.append(Paragraph(f"<b>Es mercado, no habilidad.</b> La cartera le gana con claridad a la tasa libre de riesgo, pero eso se explica por su beta de {fmt(v['BETA'])}: "
                   f"descontado el mercado, el alfa de {pct(v['ALFA_ANUAL'], 1)} anual tiene t {fmt(v['T_ALFA_NW'])} y no se puede distinguir de la suerte. "
                   f"La conclusión no cambia con Newey–West: los t casi no se mueven, porque los retornos diarios de esta cartera líquida casi no tienen autocorrelación.", B))
s.append(Paragraph(f"<b>Volatilidad: la histórica.</b> El GARCH estimado (α = {fmt(v['GARCH_ALFA'])}, β = {fmt(v['GARCH_BETA'])}) tiene persistencia {fmt(v['GARCH_PERSISTENCIA'])} "
                   f"y una vida media de {fmt(v['GARCH_VIDA_MEDIA'], 1)} días, frente a 34 del GARCH del D4. α quedó en el borde inferior de la grilla: la volatilidad de esta cartera casi no se agrupa. "
                   f"Fuera de muestra ({int(v['N_OOS'])} días), la QLIKE de la histórica ({fmt(v['QLIKE_HIST'], 3)}) es la menor, seguida de la del GARCH ({fmt(v['QLIKE_GARCH'], 3)}) "
                   f"y la de RiskMetrics ({fmt(v['QLIKE_EWMA'], 3)}). Con el GARCH, el VaR al 95 % tuvo {int(v['INCUMPL_GARCH_OOS'])} incumplimientos frente a "
                   f"{fmt(v['N_OOS']*0.05, 1)} esperados (Kupiec p = {fmt(v['KUPIEC_PVALOR_GARCH_OOS'], 3)}): sobreestima el riesgo.", B))

s.append(Paragraph("4. Una limitación de la herramienta", H))
s.append(Paragraph("La herramienta confía en los formatos que conoce. Por ejemplo, para detectar si una tasa viene en porcentaje usa un corte (más de 0,30 = en %); una tasa de 0,2 % escrita como \"0,2\" se leería como 20 %. "
                   "Si el proveedor cambia un formato, la herramienta puede entregar cifras equivocadas sin dar error. Además, la put se valora con Black–Scholes, que supone retornos normales, "
                   "aunque esta cartera tiene colas gruesas. Antes de ejecutar la cobertura pediría una cotización real a un banco.", B))

SimpleDocTemplate(PDF, pagesize=A4, leftMargin=1.5*cm, rightMargin=1.5*cm, topMargin=1.1*cm, bottomMargin=1.0*cm,
                  title="Memo E3 - Matías Rodríguez L.", author="Matías Rodríguez L.").build(s)
