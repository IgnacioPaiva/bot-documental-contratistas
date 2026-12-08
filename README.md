# Bot documental para contratistas

Un asistente por WhatsApp y Telegram que le entrega a una empresa contratista sus documentos fiscales,
laborales y de seguridad **al instante y sin errores**, y le arma el **legajo mensual** que le
exigen las operadoras de Oil & Gas.

Proyecto real, en producción, para una empresa de servicios de la cuenca neuquina.
Construido con **n8n**, documentado como se construyó: qué se decidió, por qué, y qué se
rompió en el camino.

> **Estado (diciembre 2026):** en producción por **WhatsApp y Telegram**, con número propio.
> Entrega F.931, constancias de ARCA, recibos de sueldo (pedidos por el apellido del empleado),
> balances y el resto del catálogo; probado de punta a punta en producción. Infraestructura con
> backups cifrados (restauración probada) y alertas de falla.

---

## El problema

Todos los meses, las operadoras de Oil & Gas (y las plataformas de control documental que
trabajan para ellas) le piden a cada contratista un legajo para verificar que esté en regla:
F.931 con su acuse y comprobante de pago, cuota sindical, contribuciones del convenio
petrolero, nómina del personal y de los vehículos afectados al contrato, póliza de
responsabilidad civil, plan de seguridad e higiene, registros de capacitaciones y simulacros,
reporte satelital de los conductores… **dieciséis ítems por contrato, todos los meses.**

Hoy eso se resuelve a mano: la administración le pide los papeles a la contadora, la
contadora los busca en el portal de ARCA, alguien los junta y los sube. Es el mismo llamado
todos los meses, y es fácil mandar el F.931 de mayo cuando pedían el de junio.

## La solución

Un bot de WhatsApp y Telegram al que se le pide en lenguaje natural:

- *"Mandame el 931 de junio"* → recibe el PDF exacto.
- *"El recibo de Pérez de octubre"* → el recibo de ese empleado, sin que nadie sepa su CUIL.
- *"Armame el legajo de septiembre"* → recibe un ZIP con lo que hay, y la lista de lo que falta.
- *"¿Qué falta de octubre?"* → la lista de pendientes, con quién tiene que resolver cada uno.

**El objetivo es que nadie tenga que entrar a ARCA**: que el sistema traiga solo lo que ARCA
publica, por sus servicios oficiales, a medida que se pueda. La constancia de inscripción ya
tiene un webservice identificado; para las declaraciones juradas y el F.931 se está
investigando la vía oficial. Lo que **no** se va a hacer es guardar la clave fiscal de la
empresa en un servidor para simular a una persona navegando el portal.

Mientras tanto, la carga es mínima: la contadora descarga, renombra con una convención
(`2026-06_F931_DDJJ.pdf`, `2026-10_RECIBO_PEREZ.pdf`) y lo suelta en una carpeta. Cada 5 minutos
un catalogador revisa la carpeta, arma el catálogo solo y avisa qué no entendió y por qué.

## Arquitectura

```mermaid
flowchart LR
    U["👤 Usuario"] -->|mensaje| TG[Telegram]
    U -->|mensaje| WA["WhatsApp<br/>(Cloud API de Meta)"]
    TG -->|webhook HTTPS| CF
    WA -->|webhook HTTPS| CF

    subgraph CF["☁️ Cloudflare"]
        direction TB
        AW["/webhook/* → Bypass"]
        AE["Editor → Access<br/>(código por mail)"]
    end

    CF -->|Tunnel saliente<br/>sin puertos abiertos| N8N

    subgraph VPS["🖥️ VPS Hetzner (UE) — Docker"]
        direction TB
        N8N[n8n] --- PG[(Postgres)]
        BK["backup diario<br/>pg_dump + age"]
    end

    N8N -->|catálogo exacto<br/>tipo + período| GD["📁 Google Drive<br/>+ catálogo en Sheets"]
    N8N -->|"sólo el texto del pedido"| LLM["🤖 Gemini<br/>(principal)"]
    N8N -.->|"si Gemini falla"| LLM2["🤖 Groq<br/>(respaldo, retención cero)"]
    BK -->|cifrado| R2["🔒 Cloudflare R2 (UE)<br/>30 días"]
    N8N -.->|fallas| AL["🚨 Bot de alertas"]
    BK -.->|fallas| AL
```

**Cómo viaja un pedido:** el mensaje entra por un webhook público (lo único abierto), pasa por
el túnel de Cloudflare hasta n8n, un workflow de canal (uno por Telegram, otro por WhatsApp)
lo normaliza y llama al mismo núcleo, el modelo de IA interpreta *qué* documento se pide, una
búsqueda **exacta** en el catálogo encuentra el archivo, y el archivo va **del Drive al chat
sin pasar por el modelo**.

## Decisiones de diseño

Las más importantes; el detalle y las alternativas descartadas están en
[`docs/decisiones.md`](docs/decisiones.md).

| Decisión | Por qué |
|---|---|
| **Entregar un documento es una búsqueda exacta, no RAG** | "El F.931 de junio" se resuelve contra un catálogo (tipo + período → archivo). La búsqueda semántica encuentra lo *parecido*: devolvería el de mayo con total seguridad. |
| **El modelo nunca ve el contenido de lo que entrega** | El archivo va directo del Drive al chat. Un recibo de sueldo no le llega a ningún proveedor de IA. |
| **Lista blanca por `user_id` numérico de Telegram** | Un bot de Telegram es público. El `@username` se puede cambiar; el ID no. |
| **Permisos por tercero, con invitaciones de un solo uso** | Una operadora tiene derecho a ver el F.931 de su contratista; otro proveedor no. Una clave compartida se reenvía y no se sabe quién la usó. |
| **Canal separado del núcleo** | Cada canal sólo normaliza el mensaje. Sumar WhatsApp no tocó la lógica. |
| **Recibos por apellido, resueltos en código** | La contadora no va a escribir un CUIL en cada archivo. El catalogador cruza el apellido con la nómina del mes (que lee en código) y guarda el CUIL; ningún modelo ve la nómina. |
| **Cada mensaje de WhatsApp se verifica con la firma de Meta** | El webhook es público. Sin verificar `X-Hub-Signature-256`, cualquiera que conozca la URL podría hacerse pasar por un usuario autorizado. |
| **Una llamada al modelo, con respaldo en otro proveedor** | El modelo devuelve un JSON de esquema fijo y el código hace el resto. Si Gemini está saturado, responde Groq: una caída tiene que coincidir en los dos. |
| **WhatsApp primero en la experiencia del cliente** | En Argentina se usa WhatsApp; Telegram genera desconfianza. La fricción pesa más que cualquier funcionalidad. |
| **Cero puertos abiertos para n8n** | Cloudflare Tunnel sale desde el servidor. Desde internet no hay forma de llegar a n8n salvo por Cloudflare. |
| **Servidor y backups en la Unión Europea** | La UE tiene protección "adecuada" para la Ley 25.326 de datos personales; EE. UU. no. Son datos de empleados. |

## Seguridad, en capas

1. **Servidor**: acceso sólo por SSH con clave; `root` y contraseñas deshabilitados; firewall
   con un único puerto abierto (22); actualizaciones de seguridad automáticas.
2. **n8n**: escucha sólo dentro del servidor (`127.0.0.1`). El editor está detrás de
   Cloudflare Access (código de un solo uso por mail). Sólo `/webhook/*` queda público: cada
   webhook de Telegram lleva un token secreto y cada mensaje de WhatsApp se verifica con la firma
   HMAC de Meta. El número de WhatsApp tiene PIN de verificación en dos pasos, para que nadie lo
   registre en otro lado con un SMS (chip perdido o línea reasignada).
3. **Bot**: lista blanca por `user_id`, sin grupos, niveles de acceso por tipo de documento y
   registro de cada pedido con `trace_id`.
4. **Datos**: el modelo de IA sólo ve el texto del pedido. Nada con datos personales se indexa
   en un RAG. El proveedor de respaldo tiene la retención de datos desactivada.
5. **Backups**: diarios, **cifrados con [age](https://age-encryption.org) antes de salir del
   servidor**. El servidor sólo tiene la clave pública: aunque alguien entrara al servidor o al
   bucket, no podría leer ningún backup.
6. **Alertas**: cualquier falla de n8n, del servidor o de los modelos llega en segundos a un bot
   aparte. El bot del cliente nunca muestra errores técnicos.

## Lo que se rompió (y cómo se encontró)

La [bitácora](docs/bitacora.md) registra cada problema real con su síntoma, su causa y su
arreglo. Algunos ejemplos:

- **El bot no respondía, y el error hablaba de "entidades".** El nodo de Telegram de n8n manda
  Markdown por defecto, y el guion bajo de `user_id` abrió una cursiva que nunca se cerró. Los
  archivos del catálogo se llaman `2026-06_F931_DDJJ.pdf`: con Markdown, el bot habría fallado
  al nombrar *cualquier* documento. Regla: todo en HTML.
- **El backup funcionaba… al segundo intento.** El rclone que trae Ubuntu (de 2022) hace una
  operación que R2 hoy no implementa. Andaba por los reintentos; el día que fallaran los tres,
  no habría backup y nadie se enteraría.
- **El modelo se saturó en plena demo.** Un 503 del proveedor, dos veces seguidas. Al revisar
  apareció algo peor: el modelo daba 20 pedidos por día en el tier gratuito. Hoy hay un
  principal con más cuota y un respaldo en otro proveedor.
- **WhatsApp no respondía, por tres razones distintas.** La app de Meta sin publicar no
  entrega mensajes; el token no tenía acceso a la "cuenta de mensajes"; y con el número de
  prueba, Meta sólo acepta responder a un celular argentino en el formato viejo, con el 15.
- **En producción, el "Probar" de Meta llegaba y los mensajes reales no.** Faltaba un paso que
  no está en ningún panel: suscribir la cuenta de WhatsApp Business a la app, por la API.
- **El recibo de "Pérez" no se encontraba.** La nómina de ARCA escribe "NOMBRE APELLIDO", no
  "APELLIDO, NOMBRE": ahora cada palabra se compara entera, en cualquier posición.

## Fases

| Fase | Qué | Estado |
|---|---|---|
| 0 | Infraestructura de producción, bot conectado, backups y alertas | ✅ |
| 1 | MVP: catálogo automático desde el Drive, entrega por tipo y período, recibos por apellido, legajo como ZIP | ✅ en producción |
| — | Canal de WhatsApp (antes fase 8), con número propio | ✅ en producción |
| 2 | Carga de documentos mandándolos al bot | |
| 3 | Estado del legajo y recordatorios mensuales | |
| 5 | Acceso de terceros (operadoras) con permisos por documento | |
| 6 | Documentos de ARCA automáticos por sus servicios oficiales: primero la constancia de inscripción, después lo que ARCA permita | |

## Stack y costos

| | | Costo mensual |
|---|---|---|
| Orquestación | n8n 2.29 (self-hosted) + Postgres 17, en Docker | — |
| Servidor | Hetzner Cloud, 2 vCPU / 2 GB, Helsinki | ~USD 14 (con backups del disco e IPv4) |
| Red y acceso | Cloudflare Tunnel + Access + DNS | USD 0 |
| Backups | Cloudflare R2 (UE), cifrado con age | USD 0 (dentro del plan gratuito) |
| Modelos de IA | Gemini Flash Lite (principal) + Groq `gpt-oss-120b` (respaldo), en el MVP | USD 0 (tiers gratuitos) |
| Canales | Telegram Bot API · WhatsApp Cloud API (desde octubre de 2026, las respuestas se cobran a partir de la número 1.001 del mes; un bot interno no llega) | USD 0 |
| Línea de WhatsApp | Chip prepago usado sólo para verificar el número; nunca se instala la app | recarga mínima cada tanto |

## Usar la infraestructura

La carpeta [`infra/`](infra/) es reutilizable para cualquier n8n en producción:

- `docker-compose.yml`: n8n + Postgres + cloudflared, n8n escuchando sólo en `127.0.0.1`.
- `backup/`: backup diario cifrado a R2 con timer de systemd, y alerta por Telegram si falla.
- `workflows/`: el Error Workflow que avisa de fallas por Telegram.

La carpeta [`workflows/`](workflows/) tiene los workflows del bot, sin credenciales ni datos del
cliente (los IDs están reemplazados por marcadores como `<ID_PLANILLA>`):

- `nucleo.json`: el sub-workflow que comparten los canales. Identifica al usuario contra la
  lista blanca, hace **una** llamada al modelo con salida JSON de esquema fijo (Gemini, y Groq
  si Gemini falla), resuelve el pedido contra el catálogo en código (búsqueda exacta, última
  rectificativa, legajo de 16 ítems con las alternativas que acepta la operadora), registra el
  acceso y baja los archivos del Drive, en ZIP si son muchos.
- `canal-whatsapp.json`: webhook de Meta con verificación de firma, formato de WhatsApp, subida
  de PDFs a la Graph API.
- `canal-telegram.json`: el mismo contrato con el núcleo, para Telegram.
- `catalogador.json`: cada 5 minutos lee la carpeta del Drive, interpreta los nombres de archivo,
  lee la nómina en Excel (`.xls` de ARCA o `.xlsx`) para resolver apellidos, y avisa lo que no
  pudo catalogar.

La carpeta [`scripts/whatsapp/`](scripts/whatsapp/) tiene lo que el panel de Meta no deja hacer:
suscribir la cuenta a la app, poner el PIN de dos pasos, consultar el estado del nombre visible y
probar la firma del webhook sin Meta. Todos piden el token por teclado y no lo guardan.

Los secretos nunca van en el repo: cada archivo `.env.example` dice qué completar.

---

Hecho por **Ignacio Paiva** — [Traza el Impacto](https://trazaelimpacto.com) ·
Automatización con IA para empresas.

El caso es real; los datos del cliente están anonimizados.
