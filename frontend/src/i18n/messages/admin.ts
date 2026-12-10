// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

const admin: Record<string, string> = {
  'Sistema': 'System',
  'Usuarios': 'Users',
  'Configuración': 'Configuration',
  'Alias': 'Alias',
  'Alias / Tipos': 'Alias / Types',
  'Gestión de alias': 'Alias management',
  'Nombre canónico': 'Canonical name',
  'Tipo': 'Type',
  'Guardar': 'Save',
  'Eliminar': 'Delete',
  'Añadir alias': 'Add alias',
  'Workers': 'Workers',
  'Worker': 'Worker',
  'Estado': 'Status',
  'Instancias': 'Instances',
  'Ninguna instancia en marcha': 'No running instances',
  'Cola': 'Queue',
  'CPU': 'CPU',
  'Memoria': 'Memory',
  'Disco': 'Disk',
  'GPU': 'GPU',
  'Reiniciar': 'Restart',
  'Parar': 'Stop',
  'Arrancar': 'Start',
  'Configuración del sistema': 'System configuration',
  'Parámetros de procesamiento': 'Processing parameters',
  'Límites': 'Limits',
  'Opciones': 'Options',
  'Guardar configuración': 'Save configuration',
  'Configuración guardada': 'Configuration saved',
  'Error al guardar la configuración': 'Error saving configuration',
  'Nuevo worker remoto': 'New remote worker',
  'Clave de API creada': 'API key created',
  'Nombre': 'Name',
  'Clave': 'Key',
  'Eliminar worker': 'Delete worker',
  'Los alias permiten unificar entidades (ej: "Starmer" → "Keir Starmer")':
    'Aliases let you unify entities (e.g. "Starmer" → "Keir Starmer")',
  'El primer usuario registrado se convierte en administrador automáticamente':
    'The first registered user automatically becomes administrator',
  '(la configuración pedía {{count}})':
    '(configuration asked for {{count}})',
  '/min':
    '/min',
  'Admin':
    'Admin',
  'Alias (ej: starmer)':
    'Alias (e.g. starmer)',
  'Archivo seleccionado: {{name}}':
    'Selected file: {{name}}',
  'Arranca el servicio Traductor NLLB en la tabla de servicios.':
    'Start the NLLB Translator service in the services table.',
  'Arrancando':
    'Starting',
  'Añadir un worker':
    'Add a worker',
  'Añadir worker':
    'Add worker',
  'Cada worker es un proceso independiente con su propia copia de NLLB: ~1,9 GB de memoria de pico. Con la RAM libre caben':
    'Each worker is an independent process with its own copy of NLLB: ~1.9 GB peak memory. The free RAM fits',
  'Cancelado: no escribiste "SI"':
    'Cancelled: you did not type "SI"',
  'Compatible con CTranslate2 CUDA':
    'Compatible with CTranslate2 CUDA',
  'Con error':
    'Failed',
  'Configurados':
    'Configured',
  'Controlador':
    'Driver',
  'Copia de Seguridad':
    'Backup',
  'Cópiala ahora: no se volverá a mostrar.':
    'Copy it now: it will not be shown again.',
  'Descarga un archivo CSV con feeds filtrados por país. Ideal para respaldar fuentes específicas.':
    'Download a CSV file with feeds filtered by country. Ideal for backing up specific sources.',
  'Descargando… {{progress}}%':
    'Downloading… {{progress}}%',
  'Descargar Backup Feeds':
    'Download Feeds Backup',
  'Editar alias':
    'Edit alias',
  'El pack de IA no está instalado: la detección de idioma, el NER, los embeddings y el traductor están parados. Instálalo con':
    'The AI pack is not installed: language detection, NER, embeddings and the translator are stopped. Install it with',
  'El traductor sigue en CPU':
    'The translator is still running on CPU',
  'El traductor usa la GPU':
    'The translator uses the GPU',
  'Eliminará todas las noticias, feeds, traducciones, favoritos y alias. Los usuarios NO serán eliminados. Esta acción no se puede deshacer.':
    'It will delete all news, feeds, translations, favorites and aliases. Users will NOT be deleted. This action cannot be undone.',
  'En ejecución':
    'Running',
  'Equipo':
    'Machine',
  'Equipos externos que se conectan por WebSocket para traducir en paralelo.':
    'External machines that connect over WebSocket to translate in parallel.',
  'Error al arrancar los workers':
    'Error starting the workers',
  'Error al cambiar el estado':
    'Error changing the status',
  'Error al crear el worker':
    'Error creating the worker',
  'Error al eliminar el worker':
    'Error deleting the worker',
  'Error al exportar feeds':
    'Error exporting feeds',
  'Error al guardar alias':
    'Error saving alias',
  'Error al importar':
    'Error importing',
  'Error al parar los workers':
    'Error stopping the workers',
  'Error al promover usuario':
    'Error promoting user',
  'Error al quitar permisos':
    'Error removing permissions',
  'Error al regenerar la clave':
    'Error regenerating the key',
  'Error al resetear la base de datos':
    'Error resetting the database',
  'Error al restaurar la base de datos':
    'Error restoring the database',
  'Escribe "SI" para confirmar el borrado total:':
    'Type "SI" to confirm the full wipe:',
  'Estado actual':
    'Current status',
  'Estado del sistema':
    'System status',
  'Exportar CSV':
    'Export CSV',
  'Falta configurar MORENEWS_GPU_PACK_URL':
    'MORENEWS_GPU_PACK_URL is not configured',
  'Fecha de registro':
    'Registration date',
  'Feeds (CSV por país)':
    'Feeds (CSV by country)',
  'GB libres':
    'GB free',
  'GPU y traducción acelerada':
    'GPU and accelerated translation',
  'Gestión de Usuarios':
    'User management',
  'Hacer Admin':
    'Make admin',
  'Hechas':
    'Done',
  'Importados: {{inserted}}, Omitidos: {{skipped}}':
    'Imported: {{inserted}}, Skipped: {{skipped}}',
  'Información del sistema':
    'System information',
  'Instala el pack de IA para activar la traducción.':
    'Install the AI pack to enable translation.',
  'Instalando…':
    'Installing…',
  'Instancias ({{tipo}})':
    'Instances ({{tipo}})',
  'La traducción seguirá funcionando por CPU.':
    'Translation will keep running on CPU.',
  'Listo para descargar':
    'Ready to download',
  'Los servicios se arrancan y paran en la tabla de abajo; el número de workers se ajusta arriba con − / +.':
    'Services are started and stopped in the table below; the number of workers is adjusted above with − / +.',
  'Los {{count}} worker(s) están arrancando o cerrando su primer lote; la primera métrica tarda menos de un minuto.':
    'The {{count}} worker(s) are starting or closing their first batch; the first metric takes less than a minute.',
  'No cabe otro worker en RAM':
    'No room for another worker in RAM',
  'No compatible':
    'Not compatible',
  'No se pudieron ajustar los workers':
    'The workers could not be adjusted',
  'No se pudo preparar la GPU':
    'The GPU could not be prepared',
  'No se pudo {{action}} {{name}}':
    'Could not {{action}} {{name}}',
  'Nombre canónico (ej: Keir Starmer)':
    'Canonical name (e.g. Keir Starmer)',
  'Nombre del worker':
    'Worker name',
  'Nuevo alias':
    'New alias',
  'Número de workers':
    'Number of workers',
  'Ocultar':
    'Hide',
  'Pack CUDA/cuDNN no instalado':
    'CUDA/cuDNN pack not installed',
  'Pack GPU instalado ({{version}})':
    'GPU pack installed ({{version}})',
  'Parado':
    'Stopped',
  'Parando':
    'Stopping',
  'PostgreSQL y el API no se pueden parar desde aquí':
    'PostgreSQL and the API cannot be stopped from here',
  'Preparar GPU':
    'Prepare GPU',
  'Quitar Admin':
    'Remove admin',
  'Quitar un worker':
    'Remove a worker',
  'RAM libre {{free}} / {{total}} GB':
    'Free RAM {{free}} / {{total}} GB',
  'Regenerar clave de API':
    'Regenerate API key',
  'Rendimiento de la traducción':
    'Translation throughput',
  'Reseteando...':
    'Resetting...',
  'Resetear Base de Datos':
    'Reset Database',
  'Restaurando...':
    'Restoring...',
  'Restaurar Base de Datos':
    'Restore Database',
  'Ritmo':
    'Rate',
  'Ritmo (últimos 2 min)':
    'Rate (last 2 min)',
  'Ritmo global':
    'Global rate',
  'Rol':
    'Role',
  'Se refresca cada 3 s. Cada fila es un proceso real; la velocidad sale de':
    'Refreshes every 3 s. Each row is a real process; the rate comes from',
  'Selecciona un archivo de copia de seguridad (.sql o .zip)':
    'Select a backup file (.sql or .zip)',
  'Servicios del sistema':
    'System services',
  'Sin GPU NVIDIA detectada':
    'No NVIDIA GPU detected',
  'Sin instalar':
    'Not installed',
  'Sin reportar':
    'Not reporting',
  'Sin trabajo':
    'Idle',
  'Solo los administradores pueden gestionar usuarios y alias':
    'Only administrators can manage users and aliases',
  'Sube un archivo de copia de seguridad (.sql o .zip) para restaurar la base de datos. La restauración sobrescribe los datos existentes. Se recomienda restaurar después de un reset.':
    'Upload a backup file (.sql or .zip) to restore the database. Restoring overwrites the existing data. It is recommended to restore after a reset.',
  'Tarjeta':
    'Card',
  'Tipo de procesado':
    'Processing type',
  'Traducción, workers en tiempo real, servicios y GPU.':
    'Translation, real-time workers, services and GPU.',
  'Traductor con {{count}} worker(s){{detalle}}.':
    'Translator with {{count}} worker(s){{detalle}}.',
  'Tú':
    'You',
  'Worker NVIDIA activado (device=cuda)':
    'NVIDIA worker enabled (device=cuda)',
  'Worker NVIDIA no activado':
    'NVIDIA worker not enabled',
  'Workers del traductor en tiempo real':
    'Real-time translator workers',
  'Workers remotos':
    'Remote workers',
  'Zona de Peligro':
    'Danger Zone',
  'arrancados {{list}}':
    'started {{list}}',
  'arrancar':
    'start',
  'con error':
    'failed',
  'de {{total}} GB':
    'of {{total}} GB',
  'desactivado':
    'disabled',
  'en línea':
    'online',
  'fuentes':
    'sources',
  'hace {{count}} min':
    '{{count}} min ago',
  'hace {{count}} s':
    '{{count}} s ago',
  'hechas':
    'done',
  'noticias':
    'news',
  'noticias por minuto':
    'news per minute',
  'noticias/min':
    'news/min',
  'núcleos de CPU':
    'CPU cores',
  'parados {{list}}':
    'stopped {{list}}',
  'parar':
    'stop',
  'pedía {{count}} · límite por RAM':
    'asked for {{count}} · RAM limit',
  'pendientes':
    'pending',
  'protegido':
    'protected',
  'recopilando…':
    'collecting…',
  'reiniciar':
    'restart',
  'remotos en línea':
    'remote online',
  'servicios':
    'services',
  'worker {{id}}':
    'worker {{id}}',
  '{{activos}} activo(s) de {{total}}':
    '{{activos}} active of {{total}}',
  '{{count}} con error':
    '{{count}} failed',
  '{{count}} en los últimos 5 min':
    '{{count}} in the last 5 min',
  '{{count}} noticias/min':
    '{{count}} news/min',
  '{{queue}} pendientes en cola · {{done}} traducidas':
    '{{queue}} pending in queue · {{done}} translated',
  '¿Eliminar este alias?':
    'Delete this alias?',
  '¿Eliminar este worker remoto?':
    'Delete this remote worker?',
  '¿Estás seguro de que quieres BORRAR TODA LA BASE DE DATOS?\n\nEsta acción eliminará:\n- Todas las noticias\n- Todos los feeds\n- Todas las traducciones\n- Todos los favoritos\n- Todos los alias\n\nEsta acción NO se puede deshacer.':
    'Are you sure you want to WIPE THE ENTIRE DATABASE?\\n\\nThis action will delete:\\n- All news\\n- All feeds\\n- All translations\\n- All favorites\\n- All aliases\\n\\nThis action CANNOT be undone.',
  '¿Promover este usuario a administrador?':
    'Promote this user to administrator?',
  '¿Quitar permisos de administrador a este usuario?':
    'Remove administrator permissions from this user?',
  '¿REALMENTE ESTÁS SEGURO? Escribe "SI" para confirmar.':
    'ARE YOU REALLY SURE? Type "SI" to confirm.',
  '¿Regenerar la clave? La anterior dejará de funcionar.':
    'Regenerate the key? The previous one will stop working.',
  '¿Restaurar la base de datos?\n\nEsta acción sobrescribirá los datos existentes con el contenido del archivo de copia de seguridad. No se puede deshacer.':
    'Restore the database?\\n\\nThis action will overwrite the existing data with the contents of the backup file. It cannot be undone.',
  'Última actividad':
    'Last activity',
  'Últimos 5 min':
    'Last 5 min',
  'últimos 5 min':
    'last 5 min',
  'Traductores':
    'Translators',
  'Traductores remotos':
    'Remote translators',
  'No hay traductores remotos configurados':
    'No remote translators configured',
  'Número de traductores':
    'Number of translators',
  'Añadir un traductor':
    'Add a translator',
  'No cabe otro traductor en RAM':
    'No room for another translator in RAM',
  '{{activos}} activos de {{total}}':
    '{{activos}} active of {{total}}',
  'Traductores: {{count}} activos{{detalle}}.':
    'Translators: {{count}} active{{detalle}}.',
  'No se pudieron ajustar los traductores':
    'Could not adjust the translators',
  'Error al arrancar los traductores':
    'Error starting the translators',
  'Error al parar los traductores':
    'Error stopping the translators',
  'Traducción, traductores, servicios y GPU.':
    'Translation, translators, services and GPU.',
  'Los servicios se arrancan y paran en la tabla de abajo; el número de traductores se ajusta arriba con − / +.':
    'Services are started and stopped in the table below; the number of translators is adjusted above with − / +.',
}

export default admin
