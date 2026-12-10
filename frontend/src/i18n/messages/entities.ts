// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

const entities: Record<string, string> = {
  'Red de entidades': 'Entity Network',
  'Explora entidades, personas, lugares y organizaciones':
    'Explore entities, people, places and organizations',
  'Buscar entidad...': 'Search entity...',
  'Tipo': 'Type',
  'Persona': 'Person',
  'Organización': 'Organization',
  'Lugar': 'Place',
  'Tema': 'Topic',
  'Todos': 'All',
  'Más menciones': 'Most mentions',
  'Más recientes': 'Most recent',
  'Nombre A-Z': 'Name A-Z',
  'Menciones': 'Mentions',
  'Sin entidades': 'No entities found. Try a different search.',
  'Noticias mencionadas': 'Mentioned news',
  'Sin noticias que mencionen este concepto': 'No news mentions this concept.',
  'Periodo': 'Period',
  'Días': 'Days',
  'Ver noticias': 'View news',
  '👤 Persona': '👤 Person',
  '🏢 Organización': '🏢 Organization',
  '📍 Lugar': '📍 Place',
  '📰 Tema': '📰 Topic',
  'Vista de lista': 'List View',
  'Grafo de red': 'Network Graph',
  'Contraer todo': 'Collapse all',
  'Expandir todo': 'Expand all',
  'Exportar alias': 'Export aliases',
  'Importar alias': 'Import aliases',
  'Copia de la base de datos': 'Backup DB',
  'Guardar': 'Save',
  'Global': 'Global',
  'Ordenar por': 'Sort by',
  'Todas las categorías': 'All categories',
  'Término o alias...': 'Term or alias...',
  'No se encontraron entidades': 'No entities found',
  '{{count}} entidades': '{{count}} entities',
  'Configurar': 'Configure',
  'Configurar entidad': 'Configure entity',
  'Cambiar tipo': 'Change type',
  'Crear alias': 'Create alias',
  'Mueve «{{name}}» a otra categoría. Afecta a todas las etiquetas con este valor en la base de datos.':
    'Move "{{name}}" to another category. Affects all tags with this value in the database.',
  '(actual)': '(current)',
  'Guardando...': 'Saving...',
  'Crea un alias para normalizar variantes del nombre. El alias se asignará al nombre canónico que definas.':
    'Create an alias to normalize name variants. The alias will map to the canonical name you define.',
  'Alias': 'Aliases',
  '(separados por comas o saltos de línea)': '(separated by commas or newlines)',
  'p. ej.: donald trump, el presidente\ntrump':
    'e.g.: donald trump, the president\ntrump',
  'Nombre canónico': 'Canonical name',
  '(nombre normalizado correcto)': '(correct normalized name)',
  'p. ej.: Donald Trump': 'e.g.: Donald Trump',
  'Creando...': 'Creating...',
  'Cronología de «{{valor}}»': 'Timeline of "{{valor}}"',
  'Noticias sobre «{{valor}}»': 'News about "{{valor}}"',
  'Últimas {{count}} noticias · {{window}} ({{tipo}})':
    'Latest {{count}} news · {{window}} ({{tipo}})',
  '{{count}} noticias encontradas ({{tipo}})': '{{count}} news found ({{tipo}})',
  'Cargando noticias...': 'Loading news...',
  'No hay noticias de esta entidad en {{window}}.':
    'No news for this entity in {{window}}.',
  'Ninguna noticia menciona esta entidad.': 'No news mentions this entity.',
  'Se agotó el tiempo de espera. Esta entidad puede tener demasiados datos.':
    'Request timed out. This entity may have too much data.',
  'No se pudieron cargar las noticias. Inténtalo de nuevo.':
    'Failed to load news. Please try again.',
  '✅ Tipo cambiado a «{{tipo}}»': '✅ Type changed to "{{tipo}}"',
  '❌ Error: {{error}}': '❌ Error: {{error}}',
  'Error desconocido': 'Unknown error',
  '✅ {{count}} alias creados y fusionados en «{{name}}»':
    '✅ {{count}} aliases created and merged into "{{name}}"',
  'El alias ya existe': 'Alias already exists',
  '✅ Importados: {{inserted}}, omitidos: {{skipped}}':
    '✅ Imported: {{inserted}}, skipped: {{skipped}}',
  '❌ Error al importar el CSV': '❌ Error importing CSV',
  '❌ Error al generar la copia de seguridad. Comprueba que pg_dump esté disponible.':
    '❌ Error generating backup. Check that pg_dump is available.',
  'Evolución de noticias': 'News Evolution',
  'Sigue la actividad de las entidades a lo largo del tiempo':
    'Track entity activity over time',
  'Buscar y añadir': 'Search & Add',
  'Busca un concepto...': 'Search a concept...',
  'Ventana': 'Window',
  'Quitar': 'Remove',
  'Añade al menos un concepto para ver su evolución temporal.':
    'Add at least one concept to view its time evolution.',
  '{{count}} noticias': '{{count}} news',
  'búsqueda de {{tipo}}': 'search of {{tipo}}',
  'No hay etiquetas disponibles': 'No tags available',
  '{{count}} menciones': '{{count}} mentions',
  'Ver en Wikipedia': 'View on Wikipedia',
  '{{name}} - imagen de Wikipedia': '{{name}} - Wikipedia image',
  'últimas 24 horas': 'last 24 hours',
  'últimos 2 días': 'last 2 days',
  'últimos 3 días': 'last 3 days',
  'últimos 7 días': 'last 7 days',
}

export default entities
