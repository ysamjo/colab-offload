#!/usr/bin/env bash
# Verbindet die Qwen-CLI auf dem ZimaOS-Container mit dem Qwen-Server auf der Colab-GPU.
#   ./connect.sh https://xxx.trycloudflare.com      (URL aus dem Notebook)
#   ./connect.sh --status                            was gerade eingetragen ist
# Prüft den Endpunkt, merkt sich die URL und tragt sie in die Qwen-Settings ein.
set -euo pipefail

STATE_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/qwen-colab"
STATE_FILE="$STATE_DIR/url"
SETTINGS="${QWEN_SETTINGS:-$HOME/.qwen/settings.json}"
MODELS="qwen4-35b-a3b qwen3.8-27b qwen3.5-9b"

usage() { sed -n '2,5p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
[ $# -ge 1 ] || usage

if [ "$1" = "--status" ]; then
  [ -s "$STATE_FILE" ] || { echo "keine Colab-URL eingetragen"; exit 1; }
  url="$(cat "$STATE_FILE")"
  echo "URL:    $url"
  echo "Modelle: $MODELS"
  curl -fsS --max-time 10 "$url/v1/models" > /dev/null && echo "Status: erreichbar" || echo "Status: NICHT erreichbar (Colab-Runtime beendet?)"
  exit 0
fi

url="${1%/}"
case "$url" in
  http://*|https://*) ;;
  *) url="https://$url" ;;
esac
case "$url" in
  */v1) ;;
  *) url="$url/v1" ;;
esac

echo "Prüfe $url/models …"
if ! curl -fsS --max-time 25 -H "Authorization: Bearer ${QWEN_COLAB_KEY:-colab}" "$url/models" -o /tmp/qwen-colab-models.json; then
  echo "Endpunkt antwortet nicht – Tunnel-URL falsch oder Runtime beendet." >&2
  exit 1
fi
python3 -c "
import json
d=json.load(open('/tmp/qwen-colab-models.json'))
ids=[m['id'] for m in d.get('data',[])]
print(f'Endpunkt erreichbar, {len(ids)} Modell(e):', ', '.join(ids[:8]) + (' …' if len(ids) > 8 else ''))
"

mkdir -p "$STATE_DIR"
printf '%s\n' "$url" > "$STATE_FILE"

python3 - "$url" "$SETTINGS" <<'PY'
import json, os, sys
url, path = sys.argv[1], sys.argv[2]
if not os.path.exists(path):
    sys.exit(f"{path} fehlt – erst die Qwen-CLI einmal starten")
s = json.load(open(path))
models = s.setdefault("modelProviders", {}).setdefault("colab", {"protocol": "openai", "models": []})["models"]
if not models:
    models.extend({"id": i, "name": i, "envKey": "COLAB_API_KEY"} for i in ("qwen4-35b-a3b", "qwen3.8-27b", "qwen3.5-9b"))
for m in models:
    m["baseUrl"] = url
    m.setdefault("envKey", "COLAB_API_KEY")
    # T4 ist langsam mit Reasoning – Colab-GPU antwortet ohne Thinking (~5s statt >2min)
    m["extraBody"] = {"enable_thinking": False}
s.setdefault("env", {}).setdefault("COLAB_API_KEY", "colab")
json.dump(s, open(path, "w"), indent=2, ensure_ascii=False)
open(path, "a").write("\n")
print(f"{len(models)} Colab-Modelle in {path} auf {url} gesetzt")
PY

cat <<EOF

Fertig. Nutzung auf dem Zima:
  qwen-colab                       # interaktiv, Modell qwen4-35b-a3b
  qwen-colab -m qwen3.8-27b        # andere Stufe
  qwen-colab -p "fasse src/ zusammen"
  hc run qwen -- qwen-colab        # als eigenes herdr-Terminal (Wrapper direkt starten)

In der normalen qwen-CLI die Colab-Modelle über /model wählen; Standard bleibt auto/qwen.
EOF
