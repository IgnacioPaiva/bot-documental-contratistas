# Decisiones de diseño

Cada decisión con lo que se descartó y por qué. Se agregan a medida que avanza el proyecto.

## Producto

### Entregar un documento es una búsqueda exacta, no RAG

- **Decisión:** catálogo en una planilla (tipo + período + archivo). El modelo sólo interpreta
  el pedido y llama a una herramienta `buscar_documento(tipo, periodo)`.
- **Descartado:** indexar los PDFs en un vector store y buscar por similitud.
- **Por qué:** la búsqueda semántica devuelve lo *parecido*. El F.931 de mayo y el de junio son
  casi idénticos: un RAG devolvería el equivocado con total confianza. En un control documental,
  un documento del mes equivocado es peor que ninguno.
- **RAG queda para:** preguntas sobre el *contenido* de documentos libres ("¿cuándo vence la
  cuota 4 del plan?"), con cita de la fuente y la regla de responder "No sé" si el dato no está.

### El catálogo se arma solo desde el nombre del archivo

- **Decisión:** convención `AAAA-MM_TIPO.ext` (y `AAAA-MM_RECIBO_<CUIL>.pdf` para recibos). Un
  workflow vigila la carpeta y cataloga cada archivo nuevo; si el nombre no se entiende, avisa.
- **Descartado:** cargar cada archivo a mano en la planilla.
- **Por qué:** con un año de historia son cientos de archivos. Para quien carga, el trabajo es
  *renombrar y soltar*.

### El modelo nunca ve el contenido de un documento que se entrega

- **Por qué:** un recibo de sueldo o un F.931 con detalle por CUIL son datos personales de
  empleados. El archivo va del Drive al chat directamente. Esto, además, permite arrancar el MVP
  con un modelo de tier gratuito: el modelo sólo ve "mandame el 931 de junio".

### Permisos por tercero, con códigos de invitación de un solo uso

- **Decisión:** cada tercero (operadora, gestora, proveedor) declara qué tipos de documento
  puede ver. Cada persona recibe un código de un solo uso que vincula su cuenta de Telegram.
- **Descartado:** una clave por proveedor.
- **Por qué:** una clave se reenvía por mail, la sigue usando alguien que ya no trabaja ahí, y no
  hay forma de saber quién la usó. Con el código, la identidad pasa a ser la cuenta de Telegram, y
  dar de baja a alguien es una celda en la planilla.

### Un modelo principal y un respaldo en otro proveedor

- **Decisión:** el núcleo hace **una sola llamada** al modelo, que devuelve un JSON con esquema
  fijo (acción, tipos, períodos, CUIL); la búsqueda en el catálogo y los textos de respuesta los
  hace el código. El principal es Gemini Flash Lite; si falla después de dos intentos (con un
  timeout de 20 s), el mismo pedido va a **otro proveedor**: Groq, con `openai/gpt-oss-120b` y
  salida estructurada.
- **Descartado:** un agente con herramientas (varias llamadas por pedido y depende del tool
  calling); Gemini Flash común (en el tier gratuito, 20 pedidos por día: una demo y un par de
  pruebas lo agotan); Gemma (con 14.400 pedidos por día, pero dio el mismo 503 de saturación en
  la prueba); un respaldo del mismo proveedor (una saturación de Google tumba a los dos).
- **Por qué:** en una demo, el modelo devolvió `503 — high demand` dos veces seguidas. El bot
  no se cayó (avisó con un mensaje amable), pero tampoco respondió. Con el respaldo en otro
  proveedor, una caída tiene que coincidir en los dos para que el usuario la note.
- **Cómo se probó:** apuntando el principal a un modelo inexistente (responde el respaldo) y
  después los dos (el usuario recibe el mensaje amable y llega la alerta).

### Retención cero en los proveedores de IA

- **Decisión:** si un proveedor permite no guardar los pedidos, se activa y se anota con la
  fecha. En Groq: *Data Controls → Inference APIs ZDR*.
- **Por qué:** sin eso, el proveedor puede guardar entradas y salidas hasta 30 días. El modelo
  sólo ve el texto del pedido, pero "ningún proveedor guarda tus pedidos" es algo concreto para
  mostrarle al cliente.

## Infraestructura

### VPS propio con n8n self-hosted

- **Descartado:** n8n Cloud; correr n8n en plataformas serverless.
- **Por qué:** control de dónde viven los datos, costo fijo bajo, y un mismo servidor sirve para
  varios clientes. Las plataformas serverless no corren un proceso de Node permanente con base
  de datos.

### Hetzner, en Helsinki, el plan de 2 GB

- **Por qué Helsinki:** la Unión Europea tiene protección "adecuada" para la Ley 25.326; mandar
  datos de empleados argentinos ahí es más fácil de justificar que a EE. UU. Y era la opción más
  barata. La latencia hasta Argentina no le importa a un bot.
- **Por qué 2 GB y no 4:** n8n + Postgres + el túnel usan ~700 MB en reposo. Con 2 GB de swap y
  los archivos binarios de n8n en disco (no en RAM), alcanza para el MVP. Agrandar el servidor
  después lleva unos minutos, sin reinstalar.

### Cloudflare Tunnel + Access, sin puertos abiertos

- **Decisión:** el servidor no abre ningún puerto para n8n. `cloudflared` sale hacia Cloudflare;
  Cloudflare pone el HTTPS y el certificado. El editor queda detrás de Access (código por mail);
  sólo `/webhook/*` queda público para que Telegram pueda entregar los mensajes.
- **Descartado:** Nginx + Let's Encrypt con los puertos 80/443 abiertos.
- **Por qué:** menos superficie de ataque y una URL estable, que Telegram necesita para su webhook.
- **Orden de configuración:** primero el candado (Access), después la puerta (el túnel). La
  primera persona que abre un n8n nuevo crea la cuenta de dueño.

### Postgres, no SQLite

- **Por qué:** backups con `pg_dump` consistentes en caliente, y es lo que recomienda n8n para
  producción.

## Backups y alertas

### Backups cifrados con age, en Cloudflare R2 (UE)

- **Decisión:** `pg_dump` + `.env` + compose, cifrado con la clave **pública** de age, subido a R2
  todos los días. R2 borra los de más de 30 días. La clave privada nunca está en el servidor.
- **Descartado:** sólo los snapshots del proveedor (no sirven si se pierde la cuenta, ni si un
  error se copia al snapshot del día siguiente); guardar los backups en la notebook (depende de
  que esté prendida).
- **Por qué el `.env` va en el backup:** sin la `N8N_ENCRYPTION_KEY`, las credenciales de una
  base restaurada son ilegibles. La prueba de restauración lo comprobó descifrando una
  credencial real.
- **La API key de R2** sólo tiene permiso sobre objetos de ese bucket.

### Un Error Workflow compartido y un bot de alertas aparte

- **Decisión:** un único workflow de alertas para todos los clientes, con su propio bot, y un
  `OnFailure=` de systemd para lo que corre fuera de n8n.
- **Por qué:** el bot del cliente es la cara del servicio; las alertas técnicas son internas. Y
  si n8n está caído, la alerta del servidor llega igual.
- **Lo que se corrigió:** un error *manejado* (el modelo falló, pero el usuario recibió el
  mensaje amable) no dispara el Error Workflow, porque para n8n la ejecución terminó bien. Esos
  avisos salían por el bot del cliente. Ahora el núcleo manda las fallas del modelo directo al
  bot de alertas; por el bot del cliente sólo sale lo que es para el cliente (un pedido de
  alguien que no está en la lista blanca).

## WhatsApp

### WhatsApp antes de lo planeado

- **Decisión:** el canal de WhatsApp pasó de la fase 8 a la par de la fase 1.
- **Por qué:** en Argentina la gente usa WhatsApp, y Telegram genera desconfianza. Para que el
  cliente lo use, la fricción de instalar otra app pesa más que cualquier funcionalidad.
- **Cómo:** un workflow de canal nuevo que normaliza el mensaje y llama **al mismo núcleo**.
  El núcleo no se tocó, salvo para reconocer usuarios por teléfono además de por `user_id` de
  Telegram. Las alertas técnicas siguen por Telegram.

### Cloud API de Meta con webhook y HTTP Request

- **Decisión:** dos nodos Webhook en la misma ruta (GET para la verificación de Meta, POST para
  los mensajes) y nodos HTTP Request contra la Graph API.
- **Por qué:** con nodos genéricos se controla cada detalle: subir el PDF a `/media` y mandarlo
  como documento, marcar como leído con indicador de "escribiendo", ignorar los avisos de
  estado (enviado, entregado, leído) que llegan por el mismo webhook.
- **El núcleo escribe en HTML de Telegram;** el canal lo pasa al formato de WhatsApp (`*negrita*`,
  `_cursiva_`). Así el núcleo no sabe de qué canal viene el pedido.

### Desarrollo con el número de prueba de Meta, cuenta y línea a nombre de quien construye

- **Decisión:** se desarrolla con el número de prueba gratuito de Meta (hasta 5 destinatarios
  verificados). La cuenta de Meta Business y la línea de producción quedan a nombre del
  desarrollador; si el cliente contrata, Meta permite migrar el número a su cuenta.
- **Por qué:** se puede mostrar el caso funcionando sin comprometer al cliente, y no hace falta
  esperar la línea para construir.
- **Mínimo privilegio:** la app de desarrollo tiene acceso sólo a la cuenta de prueba (no a
  "todas las actuales y futuras"), y el token permanente es de un usuario del sistema con los
  dos permisos de WhatsApp y nada más.

### Número propio con un chip prepago, sin la app instalada

- **Decisión:** la línea de producción es un chip prepago que sólo se usa para recibir el código
  de verificación de Meta. Nunca se instala WhatsApp en ese número: va directo a la Cloud API.
- **Por qué:** un número que ya usa WhatsApp no puede estar a la vez en la Cloud API; un chip
  aparte deja el número del bot separado de las personas.
- **Cuidados:** PIN de verificación en dos pasos puesto por la API (el panel nuevo no muestra la
  opción) y uso o recarga periódica, para que la compañía no dé de baja la línea y la reasigne.
  Sin el PIN, quien tenga ese número podría registrarlo en otro lado.
- **Límite de Meta:** sin verificar el negocio, una cuenta admite dos números.

### La firma de Meta se verifica en el workflow

- **Decisión:** el canal calcula el HMAC-SHA256 del cuerpo con la clave secreta de la app y lo
  compara con `X-Hub-Signature-256` antes de procesar nada. Si no coincide, la ejecución falla y
  llega la alerta.
- **Por qué:** el webhook tiene que ser público para que Meta llegue. El token de verificación
  sólo sirve cuando Meta registra el webhook; lo que prueba que un mensaje viene de Meta es la
  firma.
- **Cómo se probó:** con un script que manda tres pedidos al n8n local (bien firmado, firma
  falsa, sin firma) usando un aviso de estado que el canal descarta, así la prueba no le escribe
  a nadie.

### Recibos por apellido, resueltos contra la nómina

- **Decisión:** el recibo se nombra `AAAA-MM_RECIBO_APELLIDO.pdf`. El catalogador lee la nómina
  del mes (el Excel que exporta ARCA), encuentra al empleado y guarda su CUIL en el catálogo. El
  núcleo sigue buscando por CUIL: no cambió.
- **Descartado:** pedirle a la contadora el CUIL en cada archivo (no lo va a hacer); que el
  modelo lea la nómina para resolver nombres (datos personales de empleados en un proveedor de
  IA).
- **Por qué:** la carga tiene que ser lo más parecida posible a lo que la contadora ya hace. La
  nómina se guarda en el catálogo **sin remuneraciones**: sólo período, CUIL y nombre.

### Un mensaje útil para quien no está autorizado

- **Decisión:** a quien escribe sin estar en la lista blanca, el bot le pide su nombre y su
  organización, y le muestra el dato con el que se lo da de alta (su número de WhatsApp o su ID
  de Telegram). Al administrador le llega el aviso.
- **Por qué:** el que escribe sin acceso casi siempre es alguien que debería tenerlo. Darlo de
  alta pasa a ser copiar un número en la planilla.
