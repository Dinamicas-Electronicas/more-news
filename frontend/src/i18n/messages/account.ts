// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

const account: Record<string, string> = {
  'Cuenta': 'Account',
  'Gestiona tu perfil y tus preferencias': 'Manage your profile and preferences',
  'Información de la cuenta': 'Account Info',
  'Miembro desde:': 'Member since:',
  'Nombre de usuario': 'Username',
  'Correo electrónico': 'Email',
  'Contraseña': 'Password',
  'Nueva contraseña': 'New password',
  'Confirmar contraseña': 'Confirm password',
  'Guardar cambios': 'Save changes',
  'Cambios guardados': 'Changes saved',
  'Error al guardar': 'Error saving',
  'Favoritos': 'Favorites',
  'Noticias guardadas': 'Saved news',
  'Listas': 'Lists',
  'Búsquedas guardadas': 'Saved searches',
  'Cerrar sesión': 'Log out',
  'Iniciar sesión': 'Log in',
  'Crear cuenta': 'Create account',
  'Registrarse': 'Sign up',
  'Correo': 'Email',
  'Introduce tu correo': 'Enter your email',
  'Introduce tu contraseña': 'Enter your password',
  'Contraseña olvidada': 'Forgot password',
  'Bienvenido a More News': 'Welcome to More News',
  'Bienvenido de nuevo': 'Welcome back',
  'Crea tu cuenta': 'Create your account',
  'El primer usuario registrado se convierte en administrador automáticamente':
    'The first registered user automatically becomes administrator',
  'Configura tu sistema': 'Set up your system',
  'Siguiente': 'Next',
  'Anterior': 'Previous',
  'Finalizar': 'Finish',
  'Idioma': 'Language',
  'Español': 'Spanish',
  'English': 'English',
  'Modo Cloud': 'Cloud mode',
  'Modo Local': 'Local mode',
  'Estado del servidor local': 'Local server status',
  'URL del servidor': 'Server URL',
  'Puerto': 'Port',
  'Plan': 'Plan',
  'Uso': 'Usage',
  'Suscripción': 'Subscription',
  'Datos personales': 'Personal data',
  'Preferencias': 'Preferences',
  'Seguridad': 'Security',
  'Sesiones': 'Sessions',
  'Guardar': 'Save',

  // Búsqueda y portada
  '{{count}} resultados encontrados': '{{count}} results found',
  '{{count}} usos': '{{count}} uses',
  'Buscar noticias...': 'Search news...',
  'Búsquedas recientes': 'Recent searches',
  'Borrar todo': 'Clear all',
  'Limpiar': 'Clear',
  'para': 'for',
  'Error al cargar las noticias': 'Error loading news',
  'Guardar esta búsqueda': 'Save this search',
  'Búsqueda {{date}}': 'Search {{date}}',
  'búsqueda de noticias': 'news search',

  // Favoritos, listas y búsquedas guardadas
  'Ejecutar': 'Run',
  'Último uso': 'Last used',
  'Último uso {{date}}': 'Last used {{date}}',
  'Creado {{date}}': 'Created {{date}}',
  'Renombrar': 'Rename',
  'Eliminar lista': 'Delete list',
  'Última modificación': 'Last modified',
  'Fecha creación': 'Creation date',
  'Vista de cuadrícula': 'Grid view',
  'Vista de timeline': 'Timeline view',
  'palabra1, palabra2, palabra3': 'word1, word2, word3',
  'El sistema busca noticias relacionadas automáticamente':
    'The system automatically looks for related news',
  'Etiquetas de la lista': 'List tags',
  'Noticias relacionadas encontradas ({{count}})': 'Related news found ({{count}})',
  'Quitar de lista': 'Remove from list',
  'Lista vacía': 'Empty list',
  'Añade noticias desde el carrusel de noticias':
    'Add news from the news carousel',
  'Guarda noticias en favoritos haciendo clic en el corazón de cualquier noticia.':
    'Save news to favorites by clicking the heart on any news item.',
  'Crea listas para agrupar noticias por tema.':
    'Create lists to group news by topic.',
  'Guarda tus búsquedas haciendo clic en el botón "💾" en Search o Populares.':
    'Save your searches by clicking the "💾" button in Search or Popular.',

  // Cuenta
  'ID de usuario:': 'User ID:',
  'Rol:': 'Role:',
  'Administrador': 'Administrator',
  'Nueva contraseña (déjala en blanco para no cambiarla)':
    'New password (leave blank to keep the current one)',
  'Perfil actualizado correctamente': 'Profile updated successfully',

  // Login y registro
  'Inicia sesión': 'Sign in',
  'Regístrate': 'Sign up',
  '¿No tienes cuenta?': "Don't have an account?",
  '¿No tienes cuenta? Regístrate': "Don't have an account? Sign up",
  '¿Ya tienes cuenta?': 'Already have an account?',
  '¿Ya tienes cuenta? Inicia sesión': 'Already have an account? Sign in',
  'Las contraseñas no coinciden': 'Passwords do not match',
  'La contraseña debe tener al menos 6 caracteres':
    'The password must be at least 6 characters long',
  'Error al iniciar sesión': 'Error signing in',
  'Error de conexión': 'Connection error',
  'Ese email o usuario ya está registrado. Inicia sesión en lugar de registrarte.':
    'That email or username is already registered. Sign in instead of signing up.',
  'Tu sesión ha expirado. Inicia sesión de nuevo.':
    'Your session has expired. Please sign in again.',
  '🎉 ¡Felicidades! Has sido registrado como ADMINISTRADOR del sistema.':
    '🎉 Congratulations! You have been registered as ADMINISTRATOR of the system.',
  'Conectando a:': 'Connecting to:',
  'Cambiar modo de conexión': 'Change connection mode',
  'Mejora tu plan para desbloquear funciones':
    'Upgrade your plan to unlock features',
  '¿No tienes cuenta? Regístrate gratis con 5 fuentes.':
    "Don't have an account? Sign up free with 5 sources.",
  'Mejora después para desbloquear más funciones.':
    'Upgrade later to unlock more features.',

  // Asistente de bienvenida
  'Tu agregador de noticias del mundo': 'Your world news aggregator',
  'Pon tu contraseña de administrador': 'Set your administrator password',
  'Solo la necesitas para administrar More News en este equipo.':
    'You only need it to manage More News on this computer.',
  'Mínimo 6 caracteres': 'At least 6 characters',
  'Mostrar contraseña': 'Show password',
  'Ocultar contraseña': 'Hide password',
  'Repite la contraseña': 'Repeat the password',
  'Preparando…': 'Preparing…',
  'Empezar': 'Get started',
  'No se pudo crear la cuenta de administrador':
    'Could not create the administrator account',

  // Onboarding
  'Tu agregador de noticias inteligente': 'Your smart news aggregator',
  'Conecta a nuestro servidor central. Ideal para acceso desde cualquier lugar.':
    'Connect to our central server. Ideal for access from anywhere.',
  'Sincronización automática': 'Automatic sync',
  'Suscripción premium': 'Premium subscription',
  'Traducción automática': 'Automatic translation',
  'Despliega el servidor en tu teléfono. Tus datos permanecen en tu dispositivo.':
    'Deploy the server on your phone. Your data stays on your device.',
  '100% privado': '100% private',
  'Sin internet requerida': 'No internet required',
  'Compra única': 'One-time purchase',
  'Verificando...': 'Checking...',
  'Servidor detectado en {{url}}': 'Server detected at {{url}}',
  'Servidor no encontrado': 'Server not found',
  'Ocultar servidor manual': 'Hide manual server',
  'Configurar servidor manual': 'Configure server manually',
  'Verificar': 'Verify',
  'Asegúrate de que el servidor More News esté ejecutándose en tu teléfono.':
    'Make sure the More News server is running on your phone.',
  'Continuar': 'Continue',
  'El modo cloud requiere una suscripción activa.':
    'Cloud mode requires an active subscription.',
  'El modo local requiere tener More News Server instalado en tu dispositivo.':
    'Local mode requires More News Server installed on your device.',
}

export default account
