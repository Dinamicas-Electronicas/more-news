// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

const sources: Record<string, string> = {
  'Gestión de fuentes': 'Sources Management',
  'Monitorización y configuración de fuentes RSS': 'RSS feeds monitoring and configuration',
  'Importar CSV': 'Import CSV',
  'Exportar': 'Export',
  'Añadir fuente': 'Add Feed',
  'Buscar fuente por nombre o URL (p. ej. wikipedia)':
    'Search a source by name or URL (e.g. wikipedia)',
  'Búsqueda simple sobre el nombre, la descripción y la URL de la fuente':
    'Simple search over the source name, description and URL',
  'Todos': 'All',
  'Activas': 'Active',
  'Inactivas': 'Inactive',
  'Todas las categorías': 'All categories',
  'Todos los países': 'All countries',
  '¿Eliminar todas las fuentes inactivas del país seleccionado? ({{count}} fuentes)':
    'Delete all inactive feeds from the selected country? ({{count}} feeds)',
  'Eliminando...': 'Deleting...',
  'Eliminar todas las inactivas': 'Delete all inactive',
  'Nueva fuente': 'New Feed',
  'Nombre *': 'Name *',
  'URL del feed RSS *': 'RSS Feed URL *',
  'Descripción': 'Description',
  'Categoría': 'Category',
  'País': 'Country',
  'Idioma (p. ej. es, en, fr)': 'Language (e.g. es, en, fr)',
  'Añadiendo...': 'Adding...',
  'Añadir': 'Add',
  'Cancelar': 'Cancel',
  'Total: {{count}} fuentes': 'Total: {{count}} feeds',
  '{{count}} canal seleccionado': '{{count}} channel selected',
  '{{count}} canales seleccionados': '{{count}} channels selected',
  'Marcar como ya traducidos': 'Mark as already translated',
  'Añadir al listado de canales ya traducidos: sus noticias no se procesan':
    'Add to the list of channels already translated: their news is not processed',
  'Quitar del listado': 'Remove from list',
  'Quitar del listado de canales ya traducidos: volverán a traducirse':
    'Remove from the already-translated list: they will be translated again',
  'Eliminar seleccionadas': 'Delete selected',
  'Elimina las fuentes seleccionadas y sus noticias (con traducciones, tags y embeddings)':
    'Deletes the selected sources and their news (with translations, tags and embeddings)',
  '¿Eliminar {{count}} fuentes seleccionadas y todas sus noticias?':
    'Delete {{count}} selected sources and all their news?',
  '{{count}} fuentes coinciden con «{{q}}»': '{{count}} sources match “{{q}}”',
  '¿Eliminar TODAS las fuentes que coinciden con «{{q}}» y sus noticias?':
    'Delete ALL sources matching “{{q}}” and their news?',
  'Eliminar todas las que coinciden': 'Delete all matching',
  'Borra todas las fuentes que casan con la búsqueda, no solo las de esta página':
    'Deletes all sources matching the search, not just those on this page',
  'Fuente': 'Source',
  'Fuentes': 'Sources',
  'URL': 'URL',
  'Idioma': 'Lang',
  'Estado': 'Status',
  'Traducido': 'Translated',
  'Traducir': 'Translate',
  'Noticias': 'News',
  'Errores': 'Errors',
  'Acciones': 'Actions',
  'Activa': 'Active',
  'Inactiva': 'Inactive',
  'Ya en español: sus noticias no se traducen. Pulsa para volver a traducirlas.':
    'Already in Spanish: its news is not translated. Click to translate it again.',
  'Marcar como canal ya en español (no se procesa)':
    'Mark as a channel already in Spanish (not processed)',
  'Seleccionar todo': 'Select all',
  'Seleccionar': 'Select',
  'Reactivar ({{count}} errores)': 'Reactivate ({{count}} errors)',
  'Desactivar': 'Deactivate',
  'Activar': 'Activate',
  'Eliminar esta fuente y todas sus noticias?': 'Delete this source and all its news?',
  'Página {{page}} de {{pages}}': 'Page {{page}} of {{pages}}',
  'Anterior': 'Previous',
  'Siguiente': 'Next',
  'Ver': 'View',
  'Ver sitio': 'Visit site',
  'Ver feed': 'View feed',
  'Última lectura': 'Last fetch',
  'Creada': 'Created',
  'Noticias recogidas': 'Collected news',
  'Información de la fuente': 'Source information',
  'Sin descripción': 'No description',
  'Dominio': 'Domain',
  'Idioma detectado': 'Detected language',
  'Selecciona una fuente para ver sus metadatos':
    'Select a source to see its metadata',
  'Icono de la fuente': 'Source icon',
  'Fuente ya traducida': 'Already translated source',
  'La fuente se ha eliminado': 'Source deleted',
  'No se pudo eliminar la fuente': 'Could not delete the source',
  'Eliminar fuente': 'Delete source',
  'Eliminar «{{name}}» y todas sus noticias?': 'Delete “{{name}}” and all its news?',
}

export default sources
