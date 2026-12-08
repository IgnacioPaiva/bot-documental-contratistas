#!/bin/bash
# Prueba la verificación de la firma de Meta (X-Hub-Signature-256) del workflow
# del canal de WhatsApp sin Meta ni túnel: le manda al n8n tres pedidos con la forma de un
# webhook de WhatsApp.
#
#   1. bien firmado  → tiene que pasar "¿Firma válida?" y terminar en Normalizar (verde, sin respuesta)
#   2. firma falsa   → tiene que terminar en "Firma inválida" (error)
#   3. sin firma     → tiene que terminar en "Firma inválida" (error)
#
# El cuerpo es un aviso de estado ("delivered") de un phone_number_id inexistente: Normalizar lo
# descarta, así que el bot no le manda nada a nadie ni llama al núcleo.
#
# La clave secreta de la app se pide por teclado, no se muestra y no se guarda en ningún archivo.
#
# Uso:  ./probar-firma-whatsapp.sh [URL]
#       URL por defecto: http://localhost:5678/webhook/bot-whatsapp (el workflow tiene que estar activo)

set -euo pipefail
URL="${1:-http://localhost:5678/webhook/bot-whatsapp}"

read -r -s -p "Clave secreta de la app de Meta: " SECRETO; echo
[ -n "$SECRETO" ] || { echo "Clave vacía."; exit 1; }

CUERPO=$(mktemp)
trap 'rm -f "$CUERPO"' EXIT
printf '%s' '{"object":"whatsapp_business_account","entry":[{"id":"0","changes":[{"field":"messages","value":{"messaging_product":"whatsapp","metadata":{"display_phone_number":"0","phone_number_id":"0"},"statuses":[{"id":"wamid.PRUEBA_FIRMA","status":"delivered","timestamp":"0","recipient_id":"0"}]}}]}]}' > "$CUERPO"

# HMAC-SHA256 del cuerpo exacto, como lo calcula Meta. La clave va por variable de entorno,
# no por argumento (los argumentos se ven en la lista de procesos).
FIRMA=$(SECRETO="$SECRETO" python3 -c '
import hmac, hashlib, os, sys
print(hmac.new(os.environ["SECRETO"].encode(), open(sys.argv[1], "rb").read(), hashlib.sha256).hexdigest())
' "$CUERPO")
unset SECRETO

mandar() {
  local nombre="$1"; shift
  local codigo
  codigo=$(curl -s -o /dev/null -w '%{http_code}' -X POST "$URL" -H 'Content-Type: application/json' "$@" --data-binary @"$CUERPO")
  echo "$nombre → HTTP $codigo"
}

mandar "1. bien firmado" -H "X-Hub-Signature-256: sha256=$FIRMA"
sleep 1
mandar "2. firma falsa " -H "X-Hub-Signature-256: sha256=$(printf '0%.0s' {1..64})"
sleep 1
mandar "3. sin firma   "

echo
echo "El webhook responde 200 a los tres (contesta antes de verificar). El resultado está en n8n →"
echo "el canal de WhatsApp → Executions: 1 en verde, 2 y 3 en rojo con \"Firma de Meta inválida\"."
