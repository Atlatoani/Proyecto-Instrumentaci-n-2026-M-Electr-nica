import streamlit as st
import serial
import serial.tools.list_ports
import numpy as np
import pandas as pd
import plotly.graph_objects as go
from plotly.subplots import make_subplots
import json
import os
from datetime import datetime

# ==============================================================================
# CONFIGURACIÓN DE PÁGINA Y CONSTANTES
# ==============================================================================
st.set_page_config(
    page_title="Analizador EIS - Altera DE2",
    page_icon="⚡",
    layout="wide"
)

BAUD_RATE = 115200
TIMEOUT_S = 15.0
RS_MAP = {0: 10000.0, 1: 100000.0}
CAL_FILE = "calibracion_eis.json"

# Inicializar variables de estado de sesión
if "cal_data" not in st.session_state:
    if os.path.exists(CAL_FILE):
        with open(CAL_FILE, "r", encoding="utf-8") as f:
            st.session_state.cal_data = json.load(f)
    else:
        st.session_state.cal_data = None

if "temp_cal" not in st.session_state:
    st.session_state.temp_cal = {"OPEN": None, "SHORT": None, "LOAD": None}

if "df_resultados" not in st.session_state:
    st.session_state.df_resultados = None


# ==============================================================================
# FUNCIONES DE ADQUISICIÓN UART Y PROCESAMIENTO OSL
# ==============================================================================
def obtener_puertos():
    return [p.device for p in serial.tools.list_ports.comports()]


def leer_barrido_uart(puerto, num_puntos=7):
    """Lee las 7 tramas f_hz,range_sel,N,I,Q\n enviadas por la Altera DE2."""
    datos = {}
    with serial.Serial(puerto, BAUD_RATE, timeout=TIMEOUT_S) as ser:
        ser.reset_input_buffer()
        while len(datos) < num_puntos:
            linea = ser.readline().decode("ascii", errors="ignore").strip()
            if not linea:
                break
            partes = linea.split(",")
            if len(partes) != 5:
                continue
            try:
                f_hz = int(partes[0])
                range_sel = int(partes[1])
                N = int(partes[2])
                I_acc = float(partes[3])
                Q_acc = float(partes[4])
                V_complex = (2.0 / N) * complex(I_acc, -Q_acc)

                datos[f_hz] = {
                    "f_hz": f_hz,
                    "range_sel": range_sel,
                    "Rs": RS_MAP.get(range_sel, 10000.0),
                    "N": N,
                    "I": I_acc,
                    "Q": Q_acc,
                    "V_meas": V_complex
                }
            except ValueError:
                continue
    return datos


def reconstruir_impedancia(datos_dut, cal_data, c_esperado_nf=None):
    filas = []
    c_ref_nf = cal_data["C_load_ref"] * 1e9
    c_objetivo_nf = c_esperado_nf if (c_esperado_nf and c_esperado_nf > 0) else c_ref_nf

    for f_hz in sorted(datos_dut.keys()):
        f_key = str(f_hz)
        if f_key not in cal_data["frecuencias"]:
            continue
        c = cal_data["frecuencias"][f_key]
        M_o = complex(c["M_open_re"], c["M_open_im"])
        M_s = complex(c["M_short_re"], c["M_short_im"])
        M_l = complex(c["M_load_re"], c["M_load_im"])
        Z_std = complex(c["Z_std_re"], c["Z_std_im"])
        M_x = datos_dut[f_hz]["V_meas"]

        den = (M_o - M_x) * (M_l - M_s)
        if abs(den) < 1e-12:
            continue

        Z_x = Z_std * ((M_x - M_s) * (M_o - M_l)) / den
        Y_x = 1.0 / Z_x
        omega = 2.0 * np.pi * f_hz
        cp_nf = (Y_x.imag / omega) * 1e9
        rp_kohm = ((1.0 / Y_x.real) / 1e3) if abs(Y_x.real) > 1e-12 else np.inf

        # Métricas de error respecto al valor esperado/calibrado y fase ideal (-90°)
        err_cp_abs = cp_nf - c_objetivo_nf
        err_cp_pct = (err_cp_abs / c_objetivo_nf) * 100.0
        fase_deg = np.degrees(np.angle(Z_x))
        err_fase_deg = fase_deg - (-90.0)

        # Magnitud teórica del capacitor objetivo para comparar |Z|
        z_teo = 1.0 / (omega * (c_objetivo_nf * 1e-9))
        err_z_pct = ((abs(Z_x) - z_teo) / z_teo) * 100.0

        filas.append({
            "Frecuencia (Hz)": f_hz,
            "Rango": datos_dut[f_hz]["range_sel"],
            "|M_x| (V)": round(abs(M_x), 4),
            "|Z| (Ω)": round(abs(Z_x), 2),
            "Error |Z| (%)": round(err_z_pct, 2),
            "Fase (°)": round(fase_deg, 2),
            "Desv. Fase (°)": round(err_fase_deg, 2),
            "Cp (nF)": round(cp_nf, 4),
            "Error Cp (nF)": round(err_cp_abs, 4),
            "Error Cp (%)": round(err_cp_pct, 2),
            "Re(Z) (Ω)": round(Z_x.real, 2),
            "Im(Z) (Ω)": round(Z_x.imag, 2),
            "Rp (kΩ)": round(rp_kohm, 2) if not np.isinf(rp_kohm) else np.inf
        })
    return pd.DataFrame(filas)


# ==============================================================================
# BARRA LATERAL (CONFIGURACIÓN Y CALIBRACIÓN OSL)
# ==============================================================================
with st.sidebar:
    st.header("⚙️ Configuración Hardware")
    puertos = obtener_puertos()
    puerto_sel = st.selectbox("Puerto COM (CH340)", puertos if puertos else ["Sin puertos"])
    if st.button("🔄 Actualizar Puertos"):
        st.rerun()

    c_load_nf = st.number_input("Capacitor Load Ref (nF)", min_value=0.1, max_value=1000.0, value=4.70, step=0.05)
    c_dut_nom_nf = st.number_input(
        "Valor Nominal DUT Esperado (nF)",
        min_value=0.1,
        max_value=1000.0,
        value=4.70,
        step=0.05,
        help="Úsalo para calcular el error relativo cuando midas un capacitor distinto al Load (ej. 10.0 nF)."
    )
    etiqueta_dut = st.text_input("Etiqueta del DUT", value="C_prueba")

    st.divider()
    st.header("🎯 Calibración 3 Términos (OSL)")

    if st.session_state.cal_data:
        c_guardada = st.session_state.cal_data.get("C_load_ref", 0) * 1e9
        st.success(f"✅ Calibración OSL activa (Load: {c_guardada:.2f} nF)")
    else:
        st.warning("⚠️ Calibración pendiente")

    col1, col2, col3 = st.columns(3)
    with col1:
        btn_open = st.button("1. OPEN", use_container_width=True)
    with col2:
        btn_short = st.button("2. SHORT", use_container_width=True)
    with col3:
        btn_load = st.button("3. LOAD", use_container_width=True)

    pasos_ok = [k for k, v in st.session_state.temp_cal.items() if v is not None]
    if pasos_ok:
        st.caption(f"Capturados en memoria: {', '.join(pasos_ok)}")

    if st.button("🗑️ Borrar Calibración Guardada", use_container_width=True):
        st.session_state.cal_data = None
        st.session_state.temp_cal = {"OPEN": None, "SHORT": None, "LOAD": None}
        if os.path.exists(CAL_FILE):
            os.remove(CAL_FILE)
        st.rerun()


# ==============================================================================
# PANEL PRINCIPAL
# ==============================================================================
st.title("⚡ Espectroscopía de Impedancia Eléctrica (EIS) — Altera DE2")

# Manejo de botones de calibración
for modo, activado in [("OPEN", btn_open), ("SHORT", btn_short), ("LOAD", btn_load)]:
    if activado:
        if puerto_sel == "Sin puertos":
            st.error("Conecta el módulo CH340 y actualiza los puertos.")
        else:
            with st.spinner(f"Capturando [{modo}]... Presiona KEY[1] en la Altera DE2."):
                datos = leer_barrido_uart(puerto_sel)
            if len(datos) == 7:
                st.session_state.temp_cal[modo] = datos
                st.toast(f"Estándar {modo} capturado correctamente.", icon="✅")

                if all(st.session_state.temp_cal[k] is not None for k in ("OPEN", "SHORT", "LOAD")):
                    c_load_f = c_load_nf * 1e-9
                    cal = {"C_load_ref": c_load_f, "frecuencias": {}}
                    for f_hz in st.session_state.temp_cal["OPEN"]:
                        M_o = st.session_state.temp_cal["OPEN"][f_hz]["V_meas"]
                        M_s = st.session_state.temp_cal["SHORT"][f_hz]["V_meas"]
                        M_l = st.session_state.temp_cal["LOAD"][f_hz]["V_meas"]
                        Z_std = 1.0 / (1j * 2.0 * np.pi * f_hz * c_load_f)
                        cal["frecuencias"][str(f_hz)] = {
                            "M_open_re": M_o.real, "M_open_im": M_o.imag,
                            "M_short_re": M_s.real, "M_short_im": M_s.imag,
                            "M_load_re": M_l.real, "M_load_im": M_l.imag,
                            "Z_std_re": Z_std.real, "Z_std_im": Z_std.imag,
                            "range_open": st.session_state.temp_cal["OPEN"][f_hz]["range_sel"],
                            "range_load": st.session_state.temp_cal["LOAD"][f_hz]["range_sel"]
                        }
                    st.session_state.cal_data = cal
                    with open(CAL_FILE, "w", encoding="utf-8") as f:
                        json.dump(cal, f, indent=4)
                    st.rerun()
            else:
                st.error(f"Barrido incompleto ({len(datos)}/7 puntos). Verifica conexión UART.")

# Botón principal de medición
col_m1, col_m2 = st.columns([1, 3])
with col_m1:
    btn_medir = st.button("▶️ MEDIR DISPOSITIVO (DUT)", type="primary", use_container_width=True)

if btn_medir:
    if not st.session_state.cal_data:
        st.error("Completa primero los 3 pasos de calibración (OPEN, SHORT, LOAD) en el panel izquierdo.")
    elif puerto_sel == "Sin puertos":
        st.error("Selecciona un puerto COM válido.")
    else:
        with st.spinner(f"Midiendo '{etiqueta_dut}'... Presiona KEY[1] en la Altera DE2."):
            datos_dut = leer_barrido_uart(puerto_sel)
        if len(datos_dut) == 7:
            st.session_state.df_resultados = reconstruir_impedancia(
                datos_dut,
                st.session_state.cal_data,
                c_esperado_nf=c_dut_nom_nf
            )
        else:
            st.error(f"Barrido incompleto ({len(datos_dut)}/7 puntos).")

# Mostrar resultados, métricas estadísticas y gráficas
df = st.session_state.df_resultados
if df is not None and not df.empty:
    n_pts = len(df)
    cp_mean = df["Cp (nF)"].mean()
    cp_std = df["Cp (nF)"].std(ddof=1) if n_pts > 1 else 0.0
    cp_sem = cp_std / np.sqrt(n_pts)
    cp_cv = (cp_std / abs(cp_mean)) * 100.0 if abs(cp_mean) > 1e-12 else 0.0
    cp_rmse = np.sqrt(np.mean(df["Error Cp (nF)"] ** 2))
    err_rel_mean = df["Error Cp (%)"].mean()
    err_abs_max = df["Error Cp (%)"].abs().max()
    fase_mean = df["Fase (°)"].mean()
    fase_std = df["Fase (°)"].std(ddof=1) if n_pts > 1 else 0.0

    # Alerta automática si el rango del ADC cambió dentro del barrido
    if df["Rango"].nunique() > 1:
        st.warning("⚠️ El bit `range_sel` cambió durante el barrido. Esto altera la escala OSL fuera de la frecuencia calibrada.")

    # Fila 1 de métricas: Dispersión y Desviación Estándar
    st.subheader("📊 Estadística de Capacitancia y Error vs. Calibración")
    m1, m2, m3, m4 = st.columns(4)
    m1.metric(
        "Capacitancia Promedio (Cp)",
        f"{cp_mean:.4f} nF",
        f"± {cp_std:.4f} nF (1σ)"
    )
    m2.metric(
        "Desviación Estándar (σ)",
        f"{cp_std:.4f} nF",
        f"CV: {cp_cv:.2f}% | SEM: ±{cp_sem:.4f} nF",
        delta_color="off"
    )
    m3.metric(
        "Error Medio vs. Nominal",
        f"{err_rel_mean:+.2f} %",
        f"RMSE: {cp_rmse:.4f} nF | Máx: {err_abs_max:.2f}%",
        delta_color="inverse"
    )
    m4.metric(
        "Fase Promedio ± σ",
        f"{fase_mean:.2f} °",
        f"± {fase_std:.2f} ° (Ideal: -90.0°)",
        delta_color="off"
    )

    tab_graf, tab_stab, tab_tabla = st.tabs([
        "📈 Gráficas Bode & Nyquist",
        "🎯 Dispersión Cp vs. Frecuencia",
        "📋 Tabla de Errores y CSV"
    ])

    with tab_graf:
        fig = make_subplots(
            rows=1, cols=3,
            subplot_titles=("Bode: Magnitud |Z|", "Bode: Fase θ", "Diagrama de Nyquist")
        )
        fig.add_trace(go.Scatter(x=df["Frecuencia (Hz)"], y=df["|Z| (Ω)"], mode="lines+markers", name="|Z| (Ω)"), row=1, col=1)
        fig.add_trace(go.Scatter(x=df["Frecuencia (Hz)"], y=df["Fase (°)"], mode="lines+markers", name="Fase (°)"), row=1, col=2)
        fig.add_trace(go.Scatter(x=df["Re(Z) (Ω)"], y=-df["Im(Z) (Ω)"], mode="lines+markers", name="Nyquist"), row=1, col=3)

        fig.update_xaxes(type="log", title_text="Frecuencia (Hz)", row=1, col=1)
        fig.update_yaxes(type="log", title_text="|Z| (Ω)", row=1, col=1)
        fig.update_xaxes(type="log", title_text="Frecuencia (Hz)", row=1, col=2)
        fig.update_yaxes(title_text="Fase (°)", range=[-100, 10], row=1, col=2)
        fig.update_xaxes(title_text="Re(Z) (Ω)", row=1, col=3)
        fig.update_yaxes(title_text="-Im(Z) (Ω)", row=1, col=3)
        fig.update_layout(height=430, showlegend=False)

        st.plotly_chart(fig, use_container_width=True)

    with tab_stab:
        fig_cp = go.Figure()
        fig_cp.add_trace(go.Scatter(
            x=df["Frecuencia (Hz)"],
            y=df["Cp (nF)"],
            mode="lines+markers",
            name="Cp Medida (nF)",
            line=dict(width=3)
        ))
        fig_cp.add_hline(
            y=c_dut_nom_nf,
            line_dash="dash",
            line_color="green",
            annotation_text=f"Nominal ({c_dut_nom_nf:.2f} nF)"
        )
        fig_cp.add_hrect(
            y0=cp_mean - cp_std,
            y1=cp_mean + cp_std,
            fillcolor="royalblue",
            opacity=0.15,
            line_width=0,
            annotation_text="Banda ±1σ"
        )
        fig_cp.update_xaxes(type="log", title_text="Frecuencia (Hz)")
        fig_cp.update_yaxes(title_text="Capacitancia Equivalente Cp (nF)")
        fig_cp.update_layout(height=400, title="Estabilidad de Cp en Frecuencia y Banda de Desviación Estándar (±1σ)")
        st.plotly_chart(fig_cp, use_container_width=True)

    with tab_tabla:
        st.dataframe(df, use_container_width=True)
        csv_bytes = df.to_csv(index=False).encode("utf-8")
        ts = datetime.now().strftime("%Y%m%d_%H%M%S")
        st.download_button(
            label="💾 Descargar resultados completos en CSV",
            data=csv_bytes,
            file_name=f"eis_{etiqueta_dut}_{ts}.csv",
            mime="text/csv"
        )