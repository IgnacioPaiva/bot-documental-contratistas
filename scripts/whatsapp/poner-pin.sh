#!/bin/bash
# Pone (o cambia) el PIN de verificación en dos pasos del número de WhatsApp del bot.
# Sin PIN, quien reciba un código SMS en ese número (chip perdido, duplicado de SIM, línea dada de
# baja y reasignada) puede registrarlo en otro lado y quedarse con el bot.
#
# El panel nuevo de WhatsApp Manager no muestra la opción (07/12/2026), por eso va por la API:
# POST /{phone_number_id} con {"pin": "NNNNNN"}.
#
# Token y PIN se piden por teclado, no se muestran y no se guardan. Guardá el PIN en un gestor de contraseñas
# ANTES de correr esto. Correrlo en la Terminal (no desde un entorno que no deje tipear).
#
# Uso:  ./poner-pin.sh PHONE_NUMBER_ID
#       PHONE_NUMBER_ID: el identificador del número (WhatsApp Manager → Números de teléfono)

set -euo pipefail
NUM="${1:?Falta el PHONE_NUMBER_ID}"

read -r -s -p "Token del usuario del sistema de Meta: " TOKEN; echo
[ -n "$TOKEN" ] || { echo "Token vacío."; exit 1; }
read -r -s -p "PIN nuevo (6 dígitos): " PIN; echo
read -r -s -p "Repetir PIN: " PIN2; echo
[[ "$PIN" =~ ^[0-9]{6}$ ]] || { echo "El PIN tienen que ser 6 dígitos."; exit 1; }
[ "$PIN" = "$PIN2" ] || { echo "Los PIN no coinciden."; exit 1; }

# Token y PIN van en archivos temporales, no en la línea de comandos.
HDR=$(mktemp); CUERPO=$(mktemp); trap 'rm -f "$HDR" "$CUERPO"' EXIT
printf 'Authorization: Bearer %s\n' "$TOKEN" > "$HDR"
printf '{"pin":"%s"}' "$PIN" > "$CUERPO"
unset TOKEN PIN PIN2

echo "Respuesta:"
curl -s -X POST -H @"$HDR" -H 'Content-Type: application/json' --data-binary @"$CUERPO" \
  "https://graph.facebook.com/v23.0/$NUM"; echo
