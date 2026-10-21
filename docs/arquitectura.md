# Arquitectura y decisiones

## Flujo completo

1. **Creación.** Cuando toca el seguimiento de un `Programa_de_Acompa_amiento__c` (fechas `FechaProgramadaMes3__c`,
   `FechaProgramadaSeguimientoMes6__c`), `EncuestaService.crearParaPrograma` crea un `Encuesta_Calidad__c` con
   token aleatorio y una instantánea de empresa, contacto, correo y consultor (`Propietario__c`).
   *(El disparador automático —Flow/Schedulable— está pendiente.)*
2. **Envío.** El correo (hoy plantillas `PA_Mes_3` / `PA_Mes_6`, que apuntan a Microsoft Forms) llevará el enlace
   `https://<sitio>/encuestas/?t=<Token__c>` (sitio LWR: no existe el prefijo `/s/` de los sitios Aura). Al enviarlo, `Estatus__c` pasa a *Enviada*. *(Pendiente.)*
3. **Apertura.** `encuestaFormulario` lee `t` de la URL y llama a `EncuestaController.obtenerEncuesta`.
   El servidor responde un **estado** (`LISTA`, `CONTESTADA`, `EXPIRADA`, `NO_ENCONTRADA`) y, si está lista,
   las preguntas con sus valores precargados.
4. **Respuesta.** `enviarRespuestas` valida todo en el servidor, guarda en los campos reales y marca *Contestada*.
   Un enlace se contesta una sola vez (`FOR UPDATE` evita dobles envíos simultáneos).
5. **Reenvíos y enlaces viejos.** Si se crea una encuesta nueva para el mismo programa y el mismo tipo (Mes 3, Mes 6),
   las anteriores sin contestar pasan a `Reemplazada` y su enlace deja de servir (el cliente ve un aviso de que hay
   uno más reciente). Se usa un estatus propio y no `Expirada` para que una encuesta reemplazada no cuente como un
   cliente que no contestó al medir la tasa de respuesta. Las contestadas no se tocan. El flow real reutiliza la
   encuesta vigente si corre dos veces (no crea otra) y conserva la fecha del primer envío; solo la herramienta de
   pruebas fuerza una nueva en cada envío.

## Por qué un objeto con campos reales (y no JSON)

Los dashboards necesitan filtrar y agrupar por empresa, fecha, consultor y NPS. Con un campo por pregunta, los
reportes estándar de Salesforce funcionan sin transformación. Lo que sí es configurable es *qué* preguntas hay:
`Pregunta_Encuesta__mdt` mapea cada pregunta a su campo (`Campo_Destino__c`), con orden, tipo, obligatoriedad y
condición de visibilidad. Es el mismo patrón que `Plan_Trabajo_Actividad__mdt` en el proyecto de implementaciones.

La pregunta condicional "¿Se cumplen tus objetivos?" se modela como **dos preguntas** (`M3_Impacto` visible si
`Sí`, `M3_Ayuda` visible si `No`) con `Depende_De__c` / `Depende_Valor__c`. Así los dos textos quedan en campos
separados, como en el dashboard actual.

## Seguridad

- El cliente no inicia sesión: entra como **guest user** del sitio. Ese usuario no tiene acceso al objeto.
- `EncuestaController` es `without sharing` y es la **única** puerta. Su "permiso" es el token: 256 bits de
  `Crypto.generateAesKey`, de un solo uso y con vencimiento (`Fecha_Expiracion__c`, 30 días por defecto).
- Reglas que no se deben romper al modificar el controlador: nunca aceptar un Id de registro, nunca devolver
  datos que no sean los de la encuesta del token, y distinguir lo menos posible entre token inexistente y erróneo
  (ambos son `NO_ENCONTRADA`).
- El servidor no confía en el navegador: ignora preguntas ocultas y de solo lectura aunque vengan en el envío,
  valida opciones contra el picklist y la escala contra el metadata.
- **Sitio y guest user (ya versionado):** el sitio `Encuestas de calidad` (plantilla Build Your Own LWR, prefijo
  `encuestas`) tiene `authenticationType = AUTHENTICATED_WITH_PUBLIC_ACCESS_ENABLED` (acceso público; `UNAUTHENTICATED`
  no se puede fijar por deploy). Al perfil del guest user (`Encuestas de calidad Perfil`) solo se le da acceso a
  `EncuestaController` (`profiles/`). Los permission sets no aplican al guest user.
- **Por qué `AccessLevel.SYSTEM_MODE` (aprendido en pruebas reales, no obvio):** como guest, un SOQL normal
  devolvía 0 filas aunque la clase fuera `without sharing` y el perfil tuviera lectura y FLS del objeto. Las
  consultas por token (`buscarPorToken`, `preguntasActivas`) y el `update` usan `Database.queryWithBinds(...,
  AccessLevel.SYSTEM_MODE)` / `Database.update(..., AccessLevel.SYSTEM_MODE)`. Con eso el guest **no necesita
  permisos de objeto ni de campo**. No volver a SOQL estático en el camino público sin probarlo como guest:
  las pruebas de Apex corren como admin y no lo detectan.
- Un deploy de perfil solo **suma** permisos; para quitar uno hay que desplegarlo en `false`.
- La página `Home` del sitio contiene únicamente `c:encuestaFormulario`; el token llega en `?t=`.

## Front-end

| Archivo | Responsabilidad |
|---|---|
| `encuestaFormulario` | Lee el token, llama a Apex, decide pantalla (cargando, formulario, gracias, avisos). |
| `encuestaPregunta` | Dibuja un control según el tipo. Sin estado propio; emite `cambio`. |
| `encuestaUtil` | Visibilidad, validación y armado del envío. Sin DOM: se prueba con `node --test`. |

Las reglas de `encuestaUtil` son un **espejo** de las de `EncuestaService`; el servidor manda. Si se cambia una
regla, cambiarla en ambos lados. El org usa Lightning Locker, por eso no hay librerías externas.

El diseño usa tokens `--enc-*` en `encuestaFormulario.css` (colores tomados de los dashboards actuales).

## Decisiones tomadas y pendientes

| Tema | Estado |
|---|---|
| Objeto propio en vez de reutilizar `Survey__c` (paquete instalado, 0 datos) | Decidido: no encajan token + precarga + ramas |
| Empresa, correo y consultor de solo lectura; nombre editable | Propuesta; confirmar |
| Preguntas de texto abierto opcionales | Propuesta; el formulario actual no lo especifica |
| Preguntas de Mes 6 | Borrador inactivo; falta el formulario real |
| Escala 1–10 (el formulario actual) en vez de 0–10 del NPS clásico | Se respeta el formulario; 9–10 promotor, 7–8 pasivo, 1–6 detractor. Confirmar que Power BI use esos cortes |
| Origen del consultor | `Propietario__c` del programa; confirmar (hay también `Consultor_asignado_*__c`) |
| Destinatario | `Contacto__c` del programa (existe `Contacto_2__c`); confirmar |
| Mes 9 | No hay formulario; el programa tiene campos para el seguimiento a 9 meses |
| Dashboards NPS y envío de correo | Siguientes fases |

## Cómo se probó el camino público

El front-end tampoco debe mostrar nunca una página vacía: un estado que no reconozca (p. ej. uno nuevo del servidor antes de republicar el sitio) cae en un aviso genérico. Los cambios de un LWC solo llegan a los clientes al **republicar el sitio** (LWR). Las pruebas de Apex corren como admin y **no** cubren al guest user. Verificación manual hecha en `bi-tests`:
abrir `…/encuestas/?t=<token>` sin sesión, contestar y comprobar en Salesforce que `Estatus__c = Contestada`, que la
pregunta oculta quedó vacía y que `Categoria_NPS__c` es correcta; volver a abrir el enlace debe mostrar
"ya fue contestada". Para depurar al guest: TraceFlag sobre el usuario del sitio (`USER_DEBUG`) y leer el log
`UniversalPerfLogger` (el log de `/webruntime/api/apex/execute` solo trae el despacho).
