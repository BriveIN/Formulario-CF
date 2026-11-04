# Análisis: dashboard de seguimiento de encuestas

> Proyecto nuevo, separado de `encuestas_cf`. Vive en Salesforce (EvaTest), solo para usuarios internos.
> Lee los datos de `Encuesta__c` y `Respuesta_Encuesta__c` (modelo en `docs/arquitectura.md`).

## 1. Para qué sirve

Cuatro preguntas que el dashboard debe contestar de un vistazo:

| Objetivo | Pregunta que contesta | Quién lo usa |
|---|---|---|
| **Acompañamiento** (Clientes Felices) | ¿Cómo evoluciona la experiencia del cliente en Mes 3, 6 y 9? ¿Qué cuentas están en riesgo? | Clientes Felices |
| **Asesores / especialistas** | ¿Quién tiene mejor calificación, en qué solución y con cuántas respuestas? | Centro de Especialidad, líderes |
| **Temas** | ¿Qué aspectos y temas eligen más los clientes cuando algo no salió bien? | Líderes, producto |
| **Mejora continua de soluciones** | ¿Qué soluciones (Evou, Etegrity, Entorno+ Clima…) bajan o suben su calificación? | Producto, dirección |

Además, una vista para **leer encuestas y respuestas** una por una: comentarios, frases y contexto.

## 2. Recomendación: LWC en Salesforce + campos fórmula

- **Datos y cálculo:** dos campos fórmula en `Encuesta__c` (`NPS_Valor__c` y `Contestada__c`), más uno opcional de "vencida". Así cualquier reporte estándar también puede calcular NPS y tasa de respuesta.
- **Dashboard de análisis (proyecto nuevo):** LWC + Apex con consultas agregadas (`GROUP BY`) sobre `Encuesta__c` y `Respuesta_Encuesta__c`.
- **Reportes estándar:** quedan como respaldo y para exportar a Excel.
- **Por qué no solo reportes y dashboards estándar:** no dan filtros combinados fluidos, navegación de lo general al detalle ni lectura cómoda de comentarios.

## 3. Métricas (definiciones)

| Métrica | Cálculo | Campo |
|---|---|---|
| **NPS** | % Promotores (9-10) − % Detractores (1-6) | promedio de `NPS_Valor__c` (+100 Promotor, 0 Pasivo, −100 Detractor; solo Mes 3/6/9) |
| **Calificación del especialista** | promedio de `Puntaje__c` (1-10) | solo express |
| **Tasa de respuesta** | contestadas / enviadas, sin contar `Reemplazada` | promedio de `Contestada__c` (1/0) |
| **Tiempo de respuesta** | promedio de días | `Dias_Para_Contestar__c` |
| **Tendencia del acompañamiento** | NPS y promedio por pregunta en Mes 3 → 6 → 9 | `Respuesta_Encuesta__c` por `Clave_Pregunta__c` |
| **Cumplimiento de objetivos** | % Sí / Parcialmente / No | `Opcion__c` de `objetivos` |
| **Necesidades más pedidas** | conteo por opción | `Opcion__c` de `necesidades_opcion` y `siguiente_opcion` |
| **Aspectos y temas más elegidos** | conteo por aspecto y tema | `Grupo__c` / `Opcion__c` de `detalles_aspecto` y `detalles_tema` |
| **Satisfacción por capacitación/proyecto** | promedio de promedios | `Capacitaci_n__c.Satisfaccion_capacitacion__c`, `Delivery_y_Desarrollo__c.Satisfacion_del_Cliente__c` |

**Reglas importantes**

- `Puntaje__c` **no se mezcla** entre áreas: es NPS en Clientes Felices y calificación del especialista en Centro de Especialidad. Siempre se muestra separado.
- Con pocas respuestas un promedio engaña. Mostrar siempre **n** (número de respuestas) y marcar en gris lo que tenga menos de, por ejemplo, 5.
- Las express llegan a varios asistentes del mismo registro; el promedio por capacitación se agrupa por `Capacitacion__c` o `Implementacion__c`.

## 4. Pantallas propuestas

```
┌ Filtros globales (siempre visibles) ───────────────────────────┐
│ Área: [Clientes Felices ▾]  Periodo: [Últ. 6 meses ▾]          │
│ Solución: [Todas ▾]  Especialista: [Todos ▾]  Cuenta: [  ]     │
└────────────────────────────────────────────────────────────────┘
```

### A. Resumen (lo primero que se ve)
- 4 tarjetas: NPS, calificación promedio, tasa de respuesta, encuestas pendientes de seguimiento. Cada una con la flecha de cambio contra el periodo anterior.
- Gráfica de tendencia por mes.
- Lista **"Necesitan atención"**: detractores recientes y calificaciones bajas del especialista, con enlace directo a la encuesta.

### B. Acompañamiento (Clientes Felices)
- Línea Mes 3 → 6 → 9 de NPS y de cada pregunta (`sesion`, `ejecutivo`, `objetivos`).
- Barra apilada de cumplimiento de objetivos (Sí / Parcialmente / No).
- Ranking de necesidades solicitadas.
- Tabla de cuentas con su NPS por hito, con colores.

### C. Asesores
- Ranking de especialistas con promedio, **n** y tendencia.
- Al elegir uno: sus soluciones, sus temas más mencionados y sus comentarios.
- Comparación contra el promedio del equipo. Valorar si el ranking lo ve todo el mundo o solo los líderes.

### D. Temas y soluciones
- Mapa de calor: soluciones × aspectos (cuántas veces se eligió cada aspecto).
- Al hacer clic en un aspecto, sus temas ordenados por frecuencia.
- Evolución de la calificación por solución para ver si las mejoras funcionan.

### E. Explorador de encuestas
- Tabla filtrable (cuenta, contacto, encuesta, estatus, puntaje, fecha).
- Al elegir una fila, un panel lateral con todas las respuestas: estrellas, opciones, frases y comentario, y los enlaces a la cuenta, la capacitación o el proyecto.
- Búsqueda por texto en comentarios.

## 5. Experiencia de quien lo usa

- **Primero lo general, después el detalle.** Cada número es un enlace que lleva a la lista que lo respalda. Nada de tablas largas como pantalla inicial.
- **Los filtros se conservan** al cambiar de pestaña y quedan visibles, para no perder el contexto.
- **Alertas útiles:** los detractores y las calificaciones bajas se resaltan, con un botón "Dar seguimiento" que cree una tarea o la asigne al ejecutivo. Sin esto, el dashboard informa pero no mejora nada.
- **Siempre se indica el número de respuestas**, y los estados vacíos explican por qué no hay datos (sin respuestas, filtros muy estrictos).
- **Rapidez:** cargar los totales primero y el detalle después, con esqueletos de carga ligeros.
- **Accesibilidad:** colores con contraste suficiente que no sean lo único que distinga un estado (agregar icono o texto), y navegación con teclado.
- **Privacidad:** los comentarios pueden contener datos sensibles de clientes. Definir qué rol puede leerlos y si se muestran nombres de contacto.

## 6. Riesgos y huecos a resolver

1. **Estatus vencido.** Decidir entre job o fórmula antes de calcular la tasa de respuesta (decisión pendiente en `PROMPT_FASE_3.md`).
2. **Pocos datos.** Hoy hay solo 6 encuestas de prueba; hará falta generar un volumen realista para validar el diseño.
3. **Preguntas aún en validación.** Si cambian las preguntas o los aspectos, las gráficas por pregunta deben leer la metadata y no tener claves fijas en el código.
4. **No hay toques ni asistentes adicionales todavía**, así que no se pueden medir.
5. **Seguimiento a detractores:** decidir dónde se registra (tarea de Salesforce o campo de estado en la encuesta).

## 7. Siguientes pasos

1. Página de ejemplo (HTML con datos inventados) de las pantallas A a E para validar la experiencia con quien lo va a usar.
2. Con esa opinión, definir las consultas Apex y los campos fórmula en `encuestas_cf`.
3. Crear el proyecto sfdx nuevo, separado de `encuestas_cf`, conectado a EvaTest.
