// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

const alerts: Record<string, string> = {
  'Centro de alertas': 'Alert Center',
  'Detección y monitorización de picos de actividad': 'Activity spike detection and monitoring',
  'Todas': 'All',
  'Nuevas': 'New',
  'Leídas': 'Read',
  'Descartadas': 'Dismissed',
  'Tipo': 'Type',
  'Periodo': 'Period',
  'Impactos': 'Hits',
  'Línea base': 'Baseline',
  'Descartar': 'Dismiss',
  'Marcar como leída': 'Mark as read',
  'Marcar todas como leídas': 'Mark all as read',
  'No hay alertas': 'No alerts',
  'Sin alertas para este filtro': 'No alerts for this filter',
  'Ver noticias del pico': 'View spike news',
  'Ver todas las menciones': 'View all mentions',
  'Entidad': 'Entity',
  'Creada': 'Created',
  'Ratio': 'Ratio',
  '{{count}} nuevas': '{{count}} new',
  'Filtrar por tipo': 'Filter by type',
  'Filtrar por estado': 'Filter by status',
  'Alertas activas': 'Active alerts',
  'Avisa cuando un concepto aparece 5 veces o más en una hora y multiplica por 5 su media anterior (los temas exigen más; se revisa cada hora).':
    'Alerts when a concept appears 5 times or more in an hour and multiplies its previous average by 5 (topics require more; reviewed hourly).',
  '{{count}} sin leer.': '{{count}} unread.',
  '{{count}} en total.': '{{count}} total.',
  'Aún no hay alertas. El sistema revisa los picos de actividad cada hora.':
    'No alerts yet. The system reviews activity spikes every hour.',
  'Concepto': 'Concept',
  'Noticias': 'News',
  'Estado': 'Status',
  'Acciones': 'Actions',
  'Falsa alarma: no se volverá a mostrar': "False alert: won't show again",
  'Mostrar menos': 'Show less',
  'Mostrar más': 'Show more',
  'Noticias sobre «{{valor}}»': 'News about "{{valor}}"',
  '{{count}} noticias encontradas · {{tipo}} · {{periodo}}':
    '{{count}} news found · {{tipo}} · {{periodo}}',
  'Ver todas las noticias del concepto (no solo esa hora)':
    'View all news about the concept (not just that hour)',
  'Ver solo las noticias de esa hora': 'View only the news from that hour',
  'Cargando...': 'Loading...',
  'Ninguna noticia menciona este concepto.': 'No news mentions this concept.',
  'Quitar de favoritos': 'Remove from favorites',
  'Añadir a favoritos': 'Add to favorites',
  'Añadir a lista': 'Add to list',
}

export default alerts
