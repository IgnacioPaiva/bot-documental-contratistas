#!/bin/bash
# Suscribe la cuenta de WhatsApp Business (WABA) a la app de Meta, para que los mensajes reales
# del número lleguen al webhook. Sin esto, el webhook de la app recibe los "Probar" del panel pero
# no los mensajes de verdad (quedan los 2 tildes grises y no aparece ninguna ejecución en n8n).
#
# Hace: 1) muestra qué apps tiene suscriptas la WABA, 2) suscribe la app del token, 3) vuelve a mostrar.
#
# El token es el del usuario del sistema de Meta que usa n8n (el de la credencial de WhatsApp).
# Se pide por teclado, no se muestra y no se guarda en ningún archivo.
#
# Uso:  ./suscribir-waba.sh WABA_ID
#       WABA_ID: el ID de la cuenta de WhatsApp Business (WhatsApp Manager → Configuración)

set -euo pipefail
WABA="${1:?Falta el WABA_ID}"
API="https://graph.facebook.com/v23.0/$WABA/subscribed_apps"

read -r -s -p "Token del usuario del sistema de Meta: " TOKEN; echo
[ -n "$TOKEN" ] || { echo "Token vacío."; exit 1; }

# El token va en un header leído de un archivo temporal, no en la línea de comandos.
HDR=$(mktemp); trap 'rm -f "$HDR"' EXIT
printf 'Authorization: Bearer %s\n' "$TOKEN" > "$HDR"; unset TOKEN

echo "Antes:";     curl -s -H @"$HDR" "$API"; echo
echo "Suscribir:"; curl -s -X POST -H @"$HDR" "$API"; echo
echo "Después:";   curl -s -H @"$HDR" "$API"; echo
