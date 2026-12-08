# Bitácora

Qué se rompió, cómo se diagnosticó y qué regla quedó. Una entrada por problema real.

## Fase 0 — El bot no respondía: Markdown de Telegram

**Síntoma:** el Telegram Trigger recibía el mensaje (la ejecución aparecía en n8n), pero el
nodo de respuesta fallaba con:

```
Bad Request: can't parse entities: Can't find end of the entity starting at byte offset 89
```

**Diagnóstico:** el error venía de Telegram, no de n8n. "Entities" son los formatos (negrita,
cursiva). En el byte 89 del texto estaba el guion bajo de `user_id`.

**Causa:** el nodo Telegram de n8n manda el texto con `parse_mode` Markdown. El `_` abrió una
cursiva que nunca se cerraba. Lo mismo pasaría con cualquier nombre de archivo del catálogo,
que se llaman `2026-06_F931_DDJJ.pdf`.

**Arreglo:** `parse_mode: HTML` en todos los nodos que envían texto. En HTML el `_` no
significa nada; sólo hay que escapar `<`, `>` y `&` en los datos variables.

**Regla:** todo envío a Telegram en HTML, nunca Markdown.

**Lo que dejó de bueno:** el error se volvió la prueba del sistema de alertas. Para probar el
Error Workflow se volvió a poner Markdown a propósito, y la alerta llegó en segundos.

## Fase 0 — El backup funcionaba al segundo intento

**Síntoma:** el primer backup a R2 terminó con `OK`, pero el log mostraba:

```
ERROR : Failed to copy: NotImplemented: Not Implemented (501)
ERROR : Attempt 2/3 succeeded
```

**Diagnóstico:** el error era del lado de R2 (501 = "no implementado"), y el reintento
funcionaba. La versión de rclone instalada era la 1.60, de 2022.

**Causa:** el rclone del repositorio de Ubuntu es viejo y hace una operación que R2 hoy no
implementa. Funcionaba sólo por los reintentos.

**Arreglo:** rclone 1.76 desde el paquete oficial de rclone.org. El backup sale limpio en el
primer intento.

**Regla:** un "funciona" que depende de los reintentos es una falla esperando su día. Y un
paquete instalado por fuera del gestor del sistema no recibe actualizaciones automáticas:
anotarlo para revisarlo.

## Fase 0 — Prueba de restauración

No fue un problema, pero es la entrada que más importa: **un backup que nunca se restauró no
está probado.**

1. Se bajó el último backup del panel de R2 a una computadora aparte.
2. Se descifró con la clave privada de age (que nunca estuvo en el servidor).
3. Se restauró el dump en un Postgres 17 temporal: estaban los workflows, las credenciales y
   el usuario dueño.
4. Se levantó un n8n temporal de la misma versión contra esa base, con la
   `N8N_ENCRYPTION_KEY` que trae el paquete, y **pudo descifrar una credencial real**.
5. Se borró todo: el contenedor y los archivos descifrados.

El paso 4 es el que la mayoría se saltea: un backup de n8n sin su clave de cifrado restaura
una base cuyas credenciales nadie puede leer.

## Fase 0 — El sitio "no existía" para una sola computadora

**Síntoma:** recién creado el subdominio, el navegador daba `DNS_PROBE_FINISHED_NXDOMAIN`,
mientras que desde otros resolvedores el sitio respondía bien.

**Causa:** antes de crear el registro se consultó el subdominio para confirmar que estuviera
libre. El router de la red guardó la respuesta "no existe" (caché negativo, hasta ~30 minutos).
Limpiar el caché de la computadora no alcanza: el que recordaba era el router.

**Arreglo:** esperar, reiniciar el router, o usar DNS seguro (DoH) en el navegador.

**Regla:** no consultar un nombre antes de crearlo desde la misma red en la que se va a probar.

## Fase 1 — El modelo saturado en plena demo

**Síntoma:** en la primera demo con la contadora, el bot respondió "No pude procesar el pedido
en este momento" y llegó la alerta:

```
Service unavailable — This model is currently experiencing high demand.
```

**Diagnóstico:** un 503 del proveedor, no un error propio. El nodo tenía dos intentos con 3 s de
espera; la saturación duró más. Al revisar los límites apareció un problema más grande: el
modelo en uso daba **20 pedidos por día** en el tier gratuito, y ya se habían usado 13.

**Arreglo:** modelo principal con más cuota (Flash Lite, 500 por día), timeout de 20 s, y
**respaldo en otro proveedor** (Groq). Se probó forzando las tres situaciones: normal, falla
del principal, falla de los dos.

**Regla:** mirar la cuota diaria del modelo antes de una demo, y nunca depender de un solo
proveedor para la respuesta.

## Fase 1 — Las alertas técnicas le llegaban al bot del cliente

**Síntoma:** el aviso "falló el modelo" llegaba por el bot del cliente, no por el de alertas.

**Causa:** el nodo del modelo estaba configurado para seguir aunque falle (así el usuario
recibe el mensaje amable). Para n8n la ejecución terminaba bien, y el Error Workflow nunca se
disparaba. El aviso lo armaba el núcleo y lo mandaba el canal.

**Arreglo:** el núcleo manda las fallas del modelo directo al bot de alertas, con el `trace_id`
y el error de cada proveedor.

**Regla:** un error manejado no es un error para n8n. Si se maneja, también hay que avisar.

## Fase 1 — Al importar, n8n eligió la credencial equivocada

**Síntoma:** al importar el núcleo con el nodo nuevo de Groq, el nodo apareció con la
credencial de WhatsApp.

**Causa:** las dos eran del tipo *Header Auth*, y n8n asignó la primera que encontró del
mismo tipo.

**Regla:** después de importar, revisar la credencial de **cada** nodo nuevo. El respaldo con la
credencial equivocada habría fallado justo cuando hiciera falta, y no se habría notado antes.

## WhatsApp — Tres trabas de Meta, una detrás de otra

Desde afuera parecían el mismo problema ("no responde"); eran tres distintas.

**1. La app sin publicar no entrega mensajes.** El webhook estaba verificado y suscripto a
`messages`, pero el "hola" quedaba con doble tilde gris y a n8n no llegaba nada. Meta sólo
entrega mensajes reales (incluidos los del propio desarrollador) cuando la app está publicada.
Publicarla no la hace pública: el número sigue siendo de prueba.

**2. `#10 Viewer cannot access the provided Paid Message Account`.** El usuario del sistema tenía
acceso a la app y a la cuenta de WhatsApp, pero Meta ahora separa la **"cuenta de mensajes"**
(la que se factura) de la cuenta de WhatsApp. Hay que asignarle las tres, con acceso total.

**3. `#131030 Recipient phone number not in allowed list`, con el número que sí estaba en la
lista.** Particularidad de Argentina: WhatsApp manda los celulares como `549 + área + número`,
pero con el número de prueba de Meta la respuesta sólo se acepta en el formato viejo,
`54 + área + 15 + número`. Ni `549…` ni `54…` funcionan. Se encontró mandándole a n8n un
mensaje simulado con cada variante.

**Regla:** leer el código de error completo de Meta (el número entre paréntesis dice más que el
mensaje), y separar las capas: ¿llegó a n8n? ¿lo procesó el núcleo? ¿falló el envío?

## WhatsApp — El texto llegaba, los PDF no

**Síntoma:** el bot respondía "Te mando 2 documentos" pero no llegaba ningún adjunto. El nodo
que sube el archivo a Meta fallaba con *"expects the node's input data to contain a binary
file"*.

**Causa:** un nodo Code intermedio (el que pasa el texto de HTML al formato de WhatsApp)
devolvía `{ json: … }` y descartaba `binary`.

**Arreglo:** devolver también `binary` en cada item.

**Regla:** un nodo Code que transforma items tiene que conservar el binario, aunque sólo toque
el texto. Es la versión con archivos de "insertar un nodo cambia lo que reciben los de abajo".

## Producción — El "Probar" de Meta llegaba, los mensajes reales no

**Síntoma:** con el número propio ya registrado, el webhook verificado y el campo `messages`
suscripto, el botón "Probar" del panel de Meta disparaba una ejecución en n8n. Pero un "hola"
desde un celular quedaba con doble tilde gris y en n8n no aparecía nada.

**Causa:** la app está suscripta al webhook, pero la **cuenta de WhatsApp Business** también
tiene que estar suscripta a la app. Con el número de prueba eso viene hecho; con una cuenta
nueva, no. Ningún panel lo muestra.

**Arreglo:** `POST /{WABA_ID}/subscribed_apps` con el token del usuario del sistema
(`scripts/whatsapp/suscribir-waba.sh`). El siguiente "hola" llegó al instante.

**Regla:** si el "Probar" llega y lo real no, el problema está entre la cuenta y la app, no en
el webhook. Repetirlo con cada número o cuenta nueva.

## Producción — Importar un workflow no trae su configuración

**Síntoma:** al publicar en producción el canal de WhatsApp, y después el catalogador, los dos
quedaron **sin Error Workflow**: si fallaban, no iba a llegar ninguna alerta. Se notó al
revisarlos, no por una falla.

**Causa:** el JSON exportado de n8n trae nodos y conexiones, pero al importarlo no se aplican sus
*settings*, y el Error Workflow es uno de ellos.

**Arreglo:** configurarlo a mano en cada workflow publicado (⋯ → Settings → Error Workflow) y
agregarlo a la lista de chequeo de cada pasaje a producción.

**Regla:** después de importar, revisar credenciales **y** settings. Un workflow sin Error
Workflow falla en silencio.

## Producción — El recibo de "Pérez" no aparecía

**Síntoma:** la primera versión de los recibos por apellido suponía que la nómina escribe
"APELLIDO NOMBRE" y buscaba el apellido al principio.

**Causa:** al mirar una nómina real exportada de ARCA, el nombre venía como **"NOMBRE
APELLIDO"**. Con esa búsqueda, ningún recibo nombrado por apellido se habría catalogado.

**Arreglo:** cada palabra del nombre del archivo se compara como **palabra entera** en cualquier
posición del nombre (sin tildes ni mayúsculas). Los apellidos compuestos o repetidos se
desambiguan con guiones: `SAN-MARTIN`, `PEREZ-JUAN`. Si hay dos coincidencias, se rechaza con
el motivo, nunca se elige una.

**Regla:** no suponer el formato de un dato externo; mirarlo. Y ante la duda entre dos
empleados, rechazar: un recibo de sueldo entregado a quien no corresponde es el peor error
posible del bot.

## Producción — El `.xls` de ARCA no es un Excel

**Síntoma:** al abrir la nómina en el Drive, Google Sheets ofrece convertirla, y quien carga
puede terminar subiendo un `.xlsx` en lugar del `.xls` original.

**Causa:** el `.xls` que exporta ARCA es, por dentro, una **página HTML** con tablas y extensión
`.xls`. Excel lo abre igual, pero se lee distinto que un Excel real, que es lo que es el `.xlsx`.

**Arreglo:** el catalogador elige el lector por la extensión: HTML para `.xls`, Excel para
`.xlsx`. Una hoja de cálculo nativa de Google no se acepta (no es un archivo).

## Producción — Cuándo repetir un aviso

**Problema:** el catalogador corre cada 5 minutos. Avisar de cada archivo rechazado en cada
corrida serían doce avisos iguales por hora; avisar una sola vez deja mudo un rechazo cuyo motivo
cambió (por ejemplo, porque se corrigió una regla del catalogador).

**Arreglo:** el aviso se guarda junto con su motivo, y se repite sólo si el motivo cambia.

**Regla menor, del mismo día:** al publicar un workflow con disparador por tiempo, n8n reinicia
el reloj. Después de publicar, la primera corrida puede tardar el intervalo entero: no es una
falla.
