// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

const navigation: Record<string, string> = {
  'Resumen': 'Overview',
  'Monitor global': 'Global Monitor',
  'Inteligencia': 'Intelligence',
  'Tendencias': 'Trends',
  'Entidades': 'Entities',
  'Evolución': 'Evolution',
  'Alertas': 'Alerts',
  'Noticiario': 'Audio bulletin',
  'Fuentes': 'Sources',
  'Sistema': 'System',
  'Usuarios': 'Users',
  'Configuración': 'Config',
  'Administración': 'Administration',
  'Panel': 'Dashboard',
  'Buscar': 'Search',
  'Cuenta': 'Account',
  'Salir': 'Log out',
  'Iniciar sesión': 'Log in',
  'Sesión iniciada': 'Logged in',

  // Descripciones de navegación
  'Panel principal con métricas globales del sistema: noticias totales, fuentes activas, traducciones completadas, alertas activas y actividad de las últimas 24 horas.':
    'Main dashboard with global system metrics: total news, active sources, completed translations, active alerts and activity over the last 24 hours.',
  'Mapa mundial interactivo que muestra la distribución geográfica de las fuentes de noticias. Permite filtrar por región y explorar la cobertura informativa por país.':
    'Interactive world map showing the geographic distribution of news sources. Filter by region and explore news coverage by country.',
  'Explorador avanzado de noticias con filtros por país, idioma, categoría y entidad. Incluye búsqueda semántica y traducción de contenidos.':
    'Advanced news explorer with filters by country, language, category and entity. Includes semantic search and content translation.',
  'Análisis de tendencias informativas con métricas de traducción, idiomas originales detectados y actividad por hora. Visualiza el rendimiento del sistema.':
    'News trend analysis with translation metrics, detected source languages and hourly activity. Visualise system performance.',
  'Red de entidades extraídas mediante NER: personas, lugares, organizaciones y temas. Explora las relaciones y co-ocurrencias entre entidades.':
    'Network of entities extracted with NER: people, places, organisations and topics. Explore relationships and co-occurrences between entities.',
  'Análisis temporal del ciclo de vida de las noticias. Seguimiento de temas desde su primera detección hasta su maduración en el sistema.':
    'Temporal analysis of the news lifecycle. Track topics from first detection to maturity in the system.',
  'Consola de alertas de actividad informativa anómala. Detecta incrementos de cobertura sobre entidades, temas o lugares específicos.':
    'Alert console for anomalous news activity. Detects coverage spikes around specific entities, topics or places.',
  'Busca noticias, elige las que forman el informativo y genera la locución en español. Cada audio pasa por aprobación editorial antes de poder usarse.':
    'Search news, choose the items for the bulletin and generate the Spanish voice-over. Every audio goes through editorial approval before it can be used.',
  'Supervisión y gestión de fuentes RSS activas. Monitoriza fuentes por país, idioma, categoría y estado de salud.':
    'Monitoring and management of active RSS sources. Track sources by country, language, category and health status.',
  'Panel de observabilidad del sistema: estado de workers, colas de procesamiento, ingesta de noticias y métricas de rendimiento.':
    'System observability panel: worker status, processing queues, news ingestion and performance metrics.',
  'Administración de usuarios del sistema: creación, permisos, autenticación y gestión de acceso.':
    'System user administration: creation, permissions, authentication and access management.',
  'Configuración global del sistema More News: parámetros de procesamiento, límites y opciones de funcionamiento.':
    'Global More News system configuration: processing parameters, limits and runtime options.',
}

export default navigation
