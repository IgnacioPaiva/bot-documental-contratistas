#!/bin/bash
# Muestra el estado del nombre visible del número de WhatsApp (si Meta ya lo aprobó).
#   name_status / new_name_status: APPROVED, PENDING_REVIEW, DECLINED, NONE...
#   verified_name: el nombre que Meta tiene registrado.
#
# El token es el del usuario del sistema de Meta que usa n8n (el de la credencial de WhatsApp).
# Se pide por teclado, no se muestra y no se guarda en ningún archivo.
#
# Uso:  ./estado-nombre.sh PHONE_NUMBER_ID
#       PHONE_NUMBER_ID: el identificador del número (WhatsApp Manager → Números de teléfono)

set -euo pipefail
PNID="${1:?Falta el PHONE_NUMBER_ID}"
API="https://graph.facebook.com/v23.0/$PNID?fields=verified_name,name_status,new_name_status,display_phone_number,quality_rating"

read -r -s -p "Token del usuario del sistema de Meta: " TOKEN; echo
[ -n "$TOKEN" ] || { echo "Token vacío."; exit 1; }

HDR=$(mktemp); trap 'rm -f "$HDR"' EXIT
printf 'Authorization: Bearer %s\n' "$TOKEN" > "$HDR"; unset TOKEN

curl -s -H @"$HDR" "$API" | python3 -m json.tool
