# Colab-GPU-Offload mit Qwen

Nachbau des Setups aus „This Is the BEST Feature in Your Gemini Plan“ (Mark Kashef,
<https://youtu.be/nOk4XbwZvwE>) – aber komplett auf Qwen.

**Aufteilung:** Das Modell läuft auf den Compute Units des Google-AI-Abos (Colab-GPU,
llama.cpp, OpenAI-kompatibel). Der Client – Qwen Code CLI und herdr – bleibt auf dem
ZimaOS-Container und verbindet sich über einen Cloudflare-Quick-Tunnel.

```
Colab (GPU, Google Cloud)                ZimaOS-Container (Client)
┌──────────────────────────────┐         ┌─────────────────────────────┐
│ qwen-colab.ipynb             │         │ qwen  (Standard: auto/qwen) │
│  llama-server :8080          │◀──tun──▶│ qwen-colab → llama-server   │
│  proxy + Watchdog :8081      │  https  │ hc / herdr (eigenes Pane)   │
│  cloudflared → trycloudflare │         │ connect.sh trägt URL ein    │
└──────────────────────────────┘         └─────────────────────────────┘
```

## Ablauf

1. **Colab:** `qwen-colab.ipynb` hochladen, Runtime auf GPU stellen, Zellen von oben nach
   unten ausführen. Am Ende steht eine `https://….trycloudflare.com`-URL.
2. **Zima:** URL übernehmen:

   ```bash
   cd ~/projects/ysamjo/colab-offload && ./connect.sh https://xxx.trycloudflare.com
   ./connect.sh --status      # erreichbar? welche URL ist eingetragen?
   ```
3. **Arbeiten:**

   ```bash
   qwen-colab                        # interaktiv, Modell qwen4-35b-a3b
   qwen-colab -m qwen3.8-27b         # kleinere Stufe
   qwen-colab -p "fasse src/ zusammen"
   hc run qwen-colab                 # eigenes herdr-Terminal, Agent qwen-code
   qwen                              # normale CLI, /model → "… (Colab-GPU)"
   ```

Nach 20 Minuten ohne Request beendet der Watchdog `llama-server` und ruft
`runtime.unassign()` – die Compute Units laufen nicht weiter.

## Was schon eingerichtet ist

| Teil | Stand |
| --- | --- |
| `qwen` CLI (Qwen Code 0.29.4) | installiert (`/config/.npm-global/bin/qwen`), Standard `auto/qwen` über das OmniRoute-Gateway |
| Modelle | `/config/.qwen/settings.json`: Provider `omniroute` (immer da) + `colab` (`qwen4-35b-a3b`, `qwen3.8-27b`, `qwen3.5-9b`) |
| `connect.sh` | geprüft: URL-Validierung, `/v1/models`-Check, Eintrag in die Settings |
| `qwen-colab` | geprüft: spricht das eingetragene Modell an (`→ CLIENT-OK`) |
| herdr | Template `qwen` (`hc templates`); `hc run qwen "…"` startet die CLI als Agent `qwen-code` |
| `colab-mcp` | in der Qwen-CLI registriert (*Connected*) – optionaler Weg: Agent steuert den Colab-Tab |

## Qwen 4: ja, aber …

`Qwen/Qwen4-35B-A3B` ist am 03.12.2026 erschienen (MoE, multimodal). Die Gewichte sind
aber **~114 GB in bf16** – „35B“ im Namen täuscht, real sind es rund 56B Parameter.
Daraus folgt für Colab-GPUs:

| Colab-GPU | sinnvolles Modell | Größe |
| --- | --- | --- |
| A100 80 GB (Ultra) | Qwen4-35B-A3B `UD-Q4_K_M` | ~35 GB |
| A100 40 GB (Pro+) | Qwen4-35B-A3B `UD-IQ2_XS` | ~24 GB |
| L4 24 GB (Pro) | Qwen3.8-27B `UD-Q4_K_M` | ~17 GB |
| T4 16 GB (Free) | Qwen3.5-9B `Q4_K_M` | ~6 GB |

Das Notebook wählt die Stufe automatisch nach VRAM. Auf einer L4 passt Qwen 4 nicht.

## Getestet

**2026-12-06 – GPU (T4, Konto ysamjo@gmail.com mit Colab-Quota):**
- Prebuilt-CUDA-Binary (llama.cpp b13024) statt cmake-Build → Setup in ~5 min statt 20+.
- Qwen3.5-9B läuft auf der T4, Tunnel-URL → `/v1/models` ok, Streaming-Completion ~12 s.
- `connect.sh` + `qwen-colab` verbinden den Zima; Qwen-Code-CLI akzeptiert den Prompt
  und generiert. Hinweis: Qwen3.5 denkt sehr viel (Reasoning) – auf einer T4 dauert eine
  Antwort dadurch mehrere Minuten; `/thinking off` im CLI, ein größeres GPU-Tier oder
  Qwen4 (ab A100) macht es deutlich schneller.

**2026-12-05 – CPU (falsches Konto ohne Quota):**
- Colab-CPU-Runtime: llama.cpp-Server mit Qwen3.5-9B, Tunnel-URL → `/v1/models` und
  Chat-Completion antworteten; CPU-Completions überschreiten aber den 100-s-Tunnel-Cap
  (trycloudflare 524) – CPU ist praktisch unbrauchbar.
- `qwen-colab-single.ipynb` ist die Alles-in-einer-Zelle-Variante; `qwen-colab.ipynb`
  die mehrzellige. Beide wählen den Port frei (8080 kann durch einen alten Server belegt sein).

## Grenzen

- Der Tunnel ist offen (kein Passwort) – nur für die Laufzeit, danach gibt der Watchdog frei.
- Pro neuem Colab-Notebook entsteht eine frische Runtime: Build und Modell werden neu geladen
  (~10 min CPU / ~5 min GPU). Im selben Notebook-Nachlauf (gleiche Runtime) wird das übersprungen.
- Der `colab-mcp`-Weg braucht zusätzlich einen eingeloggten Colab-Tab im Browser auf dem
  Client-Rechner – der llama.cpp-Weg oben braucht das nicht.

---

## Changelog

### 2026-12-05
- Initiales Setup: Notebook, connect.sh, qwen-colab Wrapper, README
- Qwen CLI (@qwen-code/qwen-code 0.29.4) auf dem Zima als Client, OmniRoute-Gateway als Fallback
- `connect.sh` validiert die Tunnel-URL, schreibt sie in `/config/.qwen/settings.json`
- `qwen-colab` Wrapper mit `--openai-base-url/--openai-api-key` (nötig für headless Modellwahl)
- herdr Template `qwen` → `hc run qwen "…"`, `hc run qwen-colab` → eigenes Pane
- `colab-mcp` als User-MCP registriert (verbindet zum offenen Colab-Tab)
- Modell-Facts: Qwen4 (03.12.2026) = 56B real, 114 GB bf16; passende Quantisierungen je GPU-VRAM
