--
-- PostgreSQL database dump
--

\restrict oehxaCkAuMgCMmdMP7bXIDpvH65UFc8Wb13ZKf3oBVkb0qYNm2TXZQWrbnLoTJ4

-- Dumped from database version 16.16
-- Dumped by pg_dump version 16.16

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Data for Name: categorias; Type: TABLE DATA; Schema: public; Owner: -
--

INSERT INTO public.categorias (id, nombre, slug) VALUES (1, 'Ciencia', 'ciencia');
INSERT INTO public.categorias (id, nombre, slug) VALUES (2, 'Cultura', 'cultura');
INSERT INTO public.categorias (id, nombre, slug) VALUES (3, 'Deportes', 'deportes');
INSERT INTO public.categorias (id, nombre, slug) VALUES (4, 'Economía', 'economía');
INSERT INTO public.categorias (id, nombre, slug) VALUES (5, 'Educación', 'educación');
INSERT INTO public.categorias (id, nombre, slug) VALUES (6, 'Entretenimiento', 'entretenimiento');
INSERT INTO public.categorias (id, nombre, slug) VALUES (7, 'Internacional', 'internacional');
INSERT INTO public.categorias (id, nombre, slug) VALUES (8, 'Medio Ambiente', 'medio-ambiente');
INSERT INTO public.categorias (id, nombre, slug) VALUES (9, 'Moda', 'moda');
INSERT INTO public.categorias (id, nombre, slug) VALUES (10, 'Opinión', 'opinión');
INSERT INTO public.categorias (id, nombre, slug) VALUES (11, 'Política', 'política');
INSERT INTO public.categorias (id, nombre, slug) VALUES (12, 'Salud', 'salud');
INSERT INTO public.categorias (id, nombre, slug) VALUES (13, 'Sociedad', 'sociedad');
INSERT INTO public.categorias (id, nombre, slug) VALUES (14, 'Tecnología', 'tecnología');
INSERT INTO public.categorias (id, nombre, slug) VALUES (15, 'Viajes', 'viajes');


--
-- Data for Name: continentes; Type: TABLE DATA; Schema: public; Owner: -
--

INSERT INTO public.continentes (id, nombre, code) VALUES (1, 'África', 'AF');
INSERT INTO public.continentes (id, nombre, code) VALUES (2, 'América', 'AM');
INSERT INTO public.continentes (id, nombre, code) VALUES (3, 'Asia', 'AS');
INSERT INTO public.continentes (id, nombre, code) VALUES (4, 'Europa', 'EU');
INSERT INTO public.continentes (id, nombre, code) VALUES (5, 'Oceanía', 'OC');
INSERT INTO public.continentes (id, nombre, code) VALUES (6, 'Antártida', 'AN');


--
-- Data for Name: idiomas_disponibles; Type: TABLE DATA; Schema: public; Owner: -
--

INSERT INTO public.idiomas_disponibles (codigo, nombre, nombre_en, flag_emoji, activo, created_at) VALUES ('es   ', 'Español', 'Spanish', '🇪🇸', true, '2026-11-24 23:15:38.506065');
INSERT INTO public.idiomas_disponibles (codigo, nombre, nombre_en, flag_emoji, activo, created_at) VALUES ('en   ', 'English', 'English', '🇬🇧', true, '2026-11-24 23:15:38.506065');
INSERT INTO public.idiomas_disponibles (codigo, nombre, nombre_en, flag_emoji, activo, created_at) VALUES ('fr   ', 'Français', 'French', '🇫🇷', true, '2026-11-24 23:15:38.506065');
INSERT INTO public.idiomas_disponibles (codigo, nombre, nombre_en, flag_emoji, activo, created_at) VALUES ('de   ', 'Deutsch', 'German', '🇩🇪', true, '2026-11-24 23:15:38.506065');
INSERT INTO public.idiomas_disponibles (codigo, nombre, nombre_en, flag_emoji, activo, created_at) VALUES ('pt   ', 'Português', 'Portuguese', '🇵🇹', true, '2026-11-24 23:15:38.506065');
INSERT INTO public.idiomas_disponibles (codigo, nombre, nombre_en, flag_emoji, activo, created_at) VALUES ('it   ', 'Italiano', 'Italian', '🇮🇹', true, '2026-11-24 23:15:38.506065');
INSERT INTO public.idiomas_disponibles (codigo, nombre, nombre_en, flag_emoji, activo, created_at) VALUES ('ru   ', 'Русский', 'Russian', '🇷🇺', true, '2026-11-24 23:15:38.506065');
INSERT INTO public.idiomas_disponibles (codigo, nombre, nombre_en, flag_emoji, activo, created_at) VALUES ('zh   ', '中文', 'Chinese', '🇨🇳', true, '2026-11-24 23:15:38.506065');
INSERT INTO public.idiomas_disponibles (codigo, nombre, nombre_en, flag_emoji, activo, created_at) VALUES ('ja   ', '日本語', 'Japanese', '🇯🇵', true, '2026-11-24 23:15:38.506065');
INSERT INTO public.idiomas_disponibles (codigo, nombre, nombre_en, flag_emoji, activo, created_at) VALUES ('ko   ', '한국어', 'Korean', '🇰🇷', true, '2026-11-24 23:15:38.506065');
INSERT INTO public.idiomas_disponibles (codigo, nombre, nombre_en, flag_emoji, activo, created_at) VALUES ('ar   ', 'العربية', 'Arabic', '🇸🇦', true, '2026-11-24 23:15:38.506065');
INSERT INTO public.idiomas_disponibles (codigo, nombre, nombre_en, flag_emoji, activo, created_at) VALUES ('hi   ', 'हिन्दी', 'Hindi', '🇮🇳', true, '2026-11-24 23:15:38.506065');


--
-- Data for Name: paises; Type: TABLE DATA; Schema: public; Owner: -
--

INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (2, 'Albania', 4, 'AL', 'ALB');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (3, 'Alemania', 4, 'DE', 'DEU');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (4, 'Andorra', 4, 'AD', 'AND');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (5, 'Angola', 1, 'AO', 'AGO');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (7, 'Arabia Saudita', 3, 'SA', 'SAU');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (8, 'Argelia', 1, 'DZ', 'DZA');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (9, 'Argentina', 2, 'AR', 'ARG');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (10, 'Armenia', 3, 'AM', 'ARM');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (12, 'Austria', 4, 'AT', 'AUT');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (13, 'Azerbaiyán', 3, 'AZ', 'AZE');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (14, 'Bahamas', 2, 'BS', 'BHS');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (15, 'Bangladés', 3, 'BD', 'BGD');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (17, 'Baréin', 3, 'BH', 'BHR');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (18, 'Bélgica', 4, 'BE', 'BEL');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (19, 'Belice', 2, 'BZ', 'BLZ');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (20, 'Benín', 1, 'BJ', 'BEN');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (22, 'Birmania', 3, 'MM', 'MMR');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (23, 'Bolivia', 2, 'BO', 'BOL');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (24, 'Bosnia y Herzegovina', 4, 'BA', 'BIH');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (25, 'Botsuana', 1, 'BW', 'BWA');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (27, 'Brunéi', 3, 'BN', 'BRN');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (28, 'Bulgaria', 4, 'BG', 'BGR');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (29, 'Burkina Faso', 1, 'BF', 'BFA');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (30, 'Burundi', 1, 'BI', 'BDI');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (32, 'Cabo Verde', 1, 'CV', 'CPV');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (33, 'Camboya', 3, 'KH', 'KHM');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (35, 'Canadá', 2, 'CA', 'CAN');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (36, 'Catar', 3, 'QA', 'QAT');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (37, 'Chad', 1, 'TD', 'TCD');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (38, 'Chile', 2, 'CL', 'CHL');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (39, 'China', 3, 'CN', 'CHN');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (41, 'Colombia', 2, 'CO', 'COL');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (42, 'Comoras', 1, 'KM', 'COM');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (43, 'Corea del Norte', 3, 'KP', 'PRK');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (45, 'Costa de Marfil', 1, 'CI', 'CIV');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (46, 'Costa Rica', 2, 'CR', 'CRI');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (47, 'Croacia', 4, 'HR', 'HRV');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (48, 'Cuba', 2, 'CU', 'CUB');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (50, 'Dominica', 2, 'DM', 'DMA');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (51, 'Ecuador', 2, 'EC', 'ECU');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (52, 'Egipto', 1, 'EG', 'EGY');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (53, 'El Salvador', 2, 'SV', 'SLV');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (55, 'Eritrea', 1, 'ER', 'ERI');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (56, 'Eslovaquia', 4, 'SK', 'SVK');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (57, 'Eslovenia', 4, 'SI', 'SVN');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (58, 'España', 4, 'ES', 'ESP');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (60, 'Estonia', 4, 'EE', 'EST');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (61, 'Esuatini', 1, 'SZ', 'SWZ');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (62, 'Etiopía', 1, 'ET', 'ETH');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (63, 'Filipinas', 3, 'PH', 'PHL');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (65, 'Fiyi', 5, 'FJ', 'FJI');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (66, 'Francia', 4, 'FR', 'FRA');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (67, 'Gabón', 1, 'GA', 'GAB');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (68, 'Gambia', 1, 'GM', 'GMB');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (69, 'Georgia', 3, 'GE', 'GEO');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (71, 'Granada', 2, 'GD', 'GRD');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (72, 'Grecia', 4, 'GR', 'GRC');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (73, 'Guatemala', 2, 'GT', 'GTM');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (75, 'Guinea-Bisáu', 1, 'GW', 'GNB');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (76, 'Guinea Ecuatorial', 1, 'GQ', 'GNQ');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (77, 'Guyana', 2, 'GY', 'GUY');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (78, 'Haití', 2, 'HT', 'HTI');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (80, 'Hungría', 4, 'HU', 'HUN');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (81, 'India', 3, 'IN', 'IND');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (82, 'Indonesia', 3, 'ID', 'IDN');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (83, 'Irak', 3, 'IQ', 'IRQ');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (85, 'Irlanda', 4, 'IE', 'IRL');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (86, 'Islandia', 4, 'IS', 'ISL');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (88, 'Islas Salomón', 5, 'SB', 'SLB');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (89, 'Israel', 3, 'IL', 'ISR');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (90, 'Italia', 4, 'IT', 'ITA');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (91, 'Jamaica', 2, 'JM', 'JAM');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (92, 'Japón', 3, 'JP', 'JPN');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (94, 'Kazajistán', 3, 'KZ', 'KAZ');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (95, 'Kenia', 1, 'KE', 'KEN');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (96, 'Kirguistán', 3, 'KG', 'KGZ');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (98, 'Kuwait', 3, 'KW', 'KWT');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (99, 'Laos', 3, 'LA', 'LAO');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (100, 'Lesoto', 1, 'LS', 'LSO');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (101, 'Letonia', 4, 'LV', 'LVA');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (102, 'Líbano', 3, 'LB', 'LBN');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (104, 'Libia', 1, 'LY', 'LBY');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (105, 'Liechtenstein', 4, 'LI', 'LIE');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (106, 'Lituania', 4, 'LT', 'LTU');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (108, 'Macedonia del Norte', 4, 'MK', 'MKD');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (109, 'Madagascar', 1, 'MG', 'MDG');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (110, 'Malasia', 3, 'MY', 'MYS');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (111, 'Malaui', 1, 'MW', 'MWI');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (113, 'Malí', 1, 'ML', 'MLI');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (114, 'Malta', 4, 'MT', 'MLT');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (115, 'Marruecos', 1, 'MA', 'MAR');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (116, 'Mauricio', 1, 'MU', 'MUS');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (118, 'México', 2, 'MX', 'MEX');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (119, 'Micronesia', 5, 'FM', 'FSM');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (120, 'Moldavia', 4, 'MD', 'MDA');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (121, 'Mónaco', 4, 'MC', 'MCO');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (123, 'Montenegro', 4, 'ME', 'MNE');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (124, 'Mozambique', 1, 'MZ', 'MOZ');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (125, 'Namibia', 1, 'NA', 'NAM');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (126, 'Nauru', 5, 'NR', 'NRU');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (128, 'Nicaragua', 2, 'NI', 'NIC');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (129, 'Níger', 1, 'NE', 'NER');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (130, 'Nigeria', 1, 'NG', 'NGA');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (131, 'Noruega', 4, 'NO', 'NOR');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (133, 'Omán', 3, 'OM', 'OMN');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (134, 'Países Bajos', 4, 'NL', 'NLD');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (135, 'Pakistán', 3, 'PK', 'PAK');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (136, 'Palaos', 5, 'PW', 'PLW');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (138, 'Panamá', 2, 'PA', 'PAN');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (139, 'Papúa Nueva Guinea', 5, 'PG', 'PNG');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (140, 'Paraguay', 2, 'PY', 'PRY');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (141, 'Perú', 2, 'PE', 'PER');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (143, 'Portugal', 4, 'PT', 'PRT');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (144, 'Reino Unido', 4, 'GB', 'GBR');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (146, 'República Checa', 4, 'CZ', 'CZE');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (147, 'República del Congo', 1, 'CG', 'COG');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (148, 'República Democrática del Congo', 1, 'CD', 'COD');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (149, 'República Dominicana', 2, 'DO', 'DOM');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (150, 'Ruanda', 1, 'RW', 'RWA');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (151, 'Rumanía', 4, 'RO', 'ROU');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (153, 'Samoa', 5, 'WS', 'WSM');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (154, 'San Cristóbal y Nieves', 2, 'KN', 'KNA');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (155, 'San Marino', 4, 'SM', 'SMR');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (157, 'Santa Lucía', 2, 'LC', 'LCA');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (158, 'Santo Tomé y Príncipe', 1, 'ST', 'STP');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (1, 'Afganistán', 3, 'AF', 'AFG');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (6, 'Antigua y Barbuda', 2, 'AG', 'ATG');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (11, 'Australia', 5, 'AU', 'AUS');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (16, 'Barbados', 2, 'BB', 'BRB');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (21, 'Bielorrusia', 4, 'BY', 'BLR');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (26, 'Brasil', 2, 'BR', 'BRA');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (31, 'Bután', 3, 'BT', 'BTN');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (34, 'Camerún', 1, 'CM', 'CMR');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (40, 'Chipre', 3, 'CY', 'CYP');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (44, 'Corea del Sur', 3, 'KR', 'KOR');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (49, 'Dinamarca', 4, 'DK', 'DNK');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (54, 'Emiratos Árabes Unidos', 3, 'AE', 'ARE');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (59, 'Estados Unidos', 2, 'US', 'USA');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (64, 'Finlandia', 4, 'FI', 'FIN');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (70, 'Ghana', 1, 'GH', 'GHA');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (74, 'Guinea', 1, 'GN', 'GIN');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (79, 'Honduras', 2, 'HN', 'HND');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (84, 'Irán', 3, 'IR', 'IRN');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (87, 'Islas Marshall', 5, 'MH', 'MHL');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (93, 'Jordania', 3, 'JO', 'JOR');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (97, 'Kiribati', 5, 'KI', 'KIR');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (103, 'Liberia', 1, 'LR', 'LBR');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (107, 'Luxemburgo', 4, 'LU', 'LUX');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (112, 'Maldivas', 3, 'MV', 'MDV');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (117, 'Mauritania', 1, 'MR', 'MRT');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (122, 'Mongolia', 3, 'MN', 'MNG');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (127, 'Nepal', 3, 'NP', 'NPL');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (132, 'Nueva Zelanda', 5, 'NZ', 'NZL');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (137, 'Palestina', 3, 'PS', 'PSE');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (142, 'Polonia', 4, 'PL', 'POL');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (145, 'República Centroafricana', 1, 'CF', 'CAF');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (152, 'Rusia', 3, 'RU', 'RUS');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (156, 'San Vicente y las Granadinas', 2, 'VC', 'VCT');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (159, 'Senegal', 1, 'SN', 'SEN');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (160, 'Serbia', 4, 'RS', 'SRB');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (161, 'Seychelles', 1, 'SC', 'SYC');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (162, 'Sierra Leona', 1, 'SL', 'SLE');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (163, 'Singapur', 3, 'SG', 'SGP');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (164, 'Siria', 3, 'SY', 'SYR');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (165, 'Somalia', 1, 'SO', 'SOM');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (166, 'Sri Lanka', 3, 'LK', 'LKA');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (167, 'Sudáfrica', 1, 'ZA', 'ZAF');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (168, 'Sudán', 1, 'SD', 'SDN');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (169, 'Sudán del Sur', 1, 'SS', 'SSD');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (170, 'Suecia', 4, 'SE', 'SWE');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (171, 'Suiza', 4, 'CH', 'CHE');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (172, 'Surinam', 2, 'SR', 'SUR');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (173, 'Tailandia', 3, 'TH', 'THA');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (174, 'Tanzania', 1, 'TZ', 'TZA');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (175, 'Tayikistán', 3, 'TJ', 'TJK');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (176, 'Timor Oriental', 3, 'TL', 'TLS');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (177, 'Togo', 1, 'TG', 'TGO');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (178, 'Tonga', 5, 'TO', 'TON');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (179, 'Trinidad y Tobago', 2, 'TT', 'TTO');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (180, 'Túnez', 1, 'TN', 'TUN');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (181, 'Turkmenistán', 3, 'TM', 'TKM');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (182, 'Turquía', 3, 'TR', 'TUR');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (183, 'Tuvalu', 5, 'TV', 'TUV');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (184, 'Ucrania', 4, 'UA', 'UKR');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (185, 'Uganda', 1, 'UG', 'UGA');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (186, 'Uruguay', 2, 'UY', 'URY');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (187, 'Uzbekistán', 3, 'UZ', 'UZB');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (188, 'Vanuatu', 5, 'VU', 'VUT');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (189, 'Vaticano', 4, 'VA', 'VAT');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (190, 'Venezuela', 2, 'VE', 'VEN');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (191, 'Vietnam', 3, 'VN', 'VNM');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (192, 'Yemen', 3, 'YE', 'YEM');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (193, 'Yibuti', 1, 'DJ', 'DJI');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (194, 'Zambia', 1, 'ZM', 'ZMB');
INSERT INTO public.paises (id, nombre, continente_id, iso2, iso3) VALUES (195, 'Zimbabue', 1, 'ZW', 'ZWE');


--
-- Name: categorias_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.categorias_id_seq', 15, true);


--
-- Name: continentes_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.continentes_id_seq', 1, false);


--
-- Name: paises_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.paises_id_seq', 195, true);


--
-- PostgreSQL database dump complete
--

\unrestrict oehxaCkAuMgCMmdMP7bXIDpvH65UFc8Wb13ZKf3oBVkb0qYNm2TXZQWrbnLoTJ4


--
-- Configuracion inicial (antes en init-db/00 y 73)
--
INSERT INTO public.config (key, value) VALUES ('translator_type', 'cpu') ON CONFLICT (key) DO NOTHING;
-- Un worker por defecto: cada instancia de NLLB reserva ~1,8 GiB de pico.
-- Se sube desde System Status (panel) o con `more-newsctl workers N`.
INSERT INTO public.config (key, value) VALUES ('translator_workers', '1') ON CONFLICT (key) DO NOTHING;
INSERT INTO public.config (key, value) VALUES ('translator_status', 'stopped') ON CONFLICT (key) DO NOTHING;

-- More News — Agregador multilingüe de noticias RSS
-- Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
-- SPDX-License-Identifier: MIT

BEGIN;

INSERT INTO public.topics (nombre, descripcion, weight, keywords) VALUES
('Política', 'Noticias políticas y de gobierno', 3, 'política,político,gobierno,presidente,ministro,parlamento,elecciones,partido,senado,diputado'),
('Economía', 'Economía y finanzas', 3, 'economía,económico,finanzas,mercado,inflación,banco,bancos,empresa,empresas,negocio,bolsa,inversión,presupuesto,impuestos'),
('Seguridad', 'Seguridad y defensa', 3, 'seguridad,ataque,ataques,explosión,terrorismo,terrorista,ejército,militar,patrulla,armas,policía'),
('Afganistán', 'Asuntos de Afganistán', 4, 'afganistán,afgano,afgana,kabul,candahar,kandahar,herat,mazar,talibán,talibanes,emirato'),
('Conflicto', 'Conflictos y guerra', 3, 'conflicto,guerra,enfrentamiento,enfrentamientos,crisis,víctimas,frontera,invasIón,ocupación'),
('Internacional', 'Relaciones internacionales', 2, 'internacional,diplomacia,diplomático,acuerdo,acuerdos,naciones unidas,embajador,tratado,extranjero'),
('Deportes', 'Deportes y competiciones', 2, 'deportes,deporte,fútbol,futbol,partido,equipo,liga,campeonato,tenis,baloncesto,cricket,selección'),
('Salud', 'Salud y medicina', 2, 'salud,hospital,médico,médicos,enfermedad,vacuna,tratamiento,pandemia,clínica,medicina'),
('Tecnología', 'Tecnología y digital', 2, 'tecnología,internet,digital,telefonía,telecomunicaciones,software,aplicación,aplicaciones,internet,tecnológico'),
('Educación', 'Educación y enseñanza', 2, 'educación,escuela,escuelas,universidad,universidades,estudiantes,profesor,enseñanza,academia,alumnos'),
('Cultura', 'Cultura y arte', 1, 'cultura,arte,literatura,cine,música,música,patrimonio,historia,museo,libro,libros'),
('Medio Ambiente', 'Clima y medio ambiente', 2, 'medio ambiente,clima,cambio climático,contaminación,sequía,inundación,agua,ecología,desastre natural')
ON CONFLICT (nombre) DO NOTHING;

COMMIT;

-- More News — Agregador multilingüe de noticias RSS
-- Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
-- SPDX-License-Identifier: MIT

-- Re-siembra de los apellidos de las personaspoliticas.
--
-- La migracion 44 inserta estos apellidos con tipo='persona'. Solo se
-- aplicaba en la PRIMERA inicializacion de la base: al vaciar el corpus
-- (TRUNCATE de tags) esos apellidos se perdieron y el worker de NER, que
-- inserta `INSERT INTO public.tags (valor, tipo) ON CONFLICT DO NOTHING`, volvio a
-- crear las etiquetas sin el campo 'apellido'.
--
-- Consecuencia: `tags.apellido` quedaba NULL en las 208.000 etiquetas, el
-- endpoint /api/last-names devolvia una lista vacia y el filtro por apellido
-- de /api/news no encontraba nada.
--
-- Es idempotente: se puede repetir sin efectos.

INSERT INTO public.tags (valor, tipo, apellido) VALUES ('Trump', 'persona', 'Trump') ON CONFLICT (valor, tipo) DO UPDATE SET apellido = EXCLUDED.apellido;
INSERT INTO public.tags (valor, tipo, apellido) VALUES ('Meloni', 'persona', 'Meloni') ON CONFLICT (valor, tipo) DO UPDATE SET apellido = EXCLUDED.apellido;
INSERT INTO public.tags (valor, tipo, apellido) VALUES ('Biden', 'persona', 'Biden') ON CONFLICT (valor, tipo) DO UPDATE SET apellido = EXCLUDED.apellido;
INSERT INTO public.tags (valor, tipo, apellido) VALUES ('Macron', 'persona', 'Macron') ON CONFLICT (valor, tipo) DO UPDATE SET apellido = EXCLUDED.apellido;
INSERT INTO public.tags (valor, tipo, apellido) VALUES ('Scholz', 'persona', 'Scholz') ON CONFLICT (valor, tipo) DO UPDATE SET apellido = EXCLUDED.apellido;
INSERT INTO public.tags (valor, tipo, apellido) VALUES ('Musk', 'persona', 'Musk') ON CONFLICT (valor, tipo) DO UPDATE SET apellido = EXCLUDED.apellido;
INSERT INTO public.tags (valor, tipo, apellido) VALUES ('Putin', 'persona', 'Putin') ON CONFLICT (valor, tipo) DO UPDATE SET apellido = EXCLUDED.apellido;
INSERT INTO public.tags (valor, tipo, apellido) VALUES ('Zelensky', 'persona', 'Zelensky') ON CONFLICT (valor, tipo) DO UPDATE SET apellido = EXCLUDED.apellido;
INSERT INTO public.tags (valor, tipo, apellido) VALUES ('Netanyahu', 'persona', 'Netanyahu') ON CONFLICT (valor, tipo) DO UPDATE SET apellido = EXCLUDED.apellido;
INSERT INTO public.tags (valor, tipo, apellido) VALUES ('Erdoğan', 'persona', 'Erdoğan') ON CONFLICT (valor, tipo) DO UPDATE SET apellido = EXCLUDED.apellido;
INSERT INTO public.tags (valor, tipo, apellido) VALUES ('Erdogan', 'persona', 'Erdogan') ON CONFLICT (valor, tipo) DO UPDATE SET apellido = EXCLUDED.apellido;
INSERT INTO public.tags (valor, tipo, apellido) VALUES ('Johnson', 'persona', 'Johnson') ON CONFLICT (valor, tipo) DO UPDATE SET apellido = EXCLUDED.apellido;
INSERT INTO public.tags (valor, tipo, apellido) VALUES ('Trudeau', 'persona', 'Trudeau') ON CONFLICT (valor, tipo) DO UPDATE SET apellido = EXCLUDED.apellido;
INSERT INTO public.tags (valor, tipo, apellido) VALUES ('Moreno', 'persona', 'Moreno') ON CONFLICT (valor, tipo) DO UPDATE SET apellido = EXCLUDED.apellido;
INSERT INTO public.tags (valor, tipo, apellido) VALUES ('Lula', 'persona', 'Lula') ON CONFLICT (valor, tipo) DO UPDATE SET apellido = EXCLUDED.apellido;
INSERT INTO public.tags (valor, tipo, apellido) VALUES ('Milei', 'persona', 'Milei') ON CONFLICT (valor, tipo) DO UPDATE SET apellido = EXCLUDED.apellido;
INSERT INTO public.tags (valor, tipo, apellido) VALUES ('Albright', 'persona', 'Albright') ON CONFLICT (valor, tipo) DO UPDATE SET apellido = EXCLUDED.apellido;

CREATE INDEX IF NOT EXISTS idx_tags_valor_tipo_apellido ON public.tags (valor, tipo, apellido);

--
-- Feature flags (antes init-db/72-orchestration-jobs.sql)
--
INSERT INTO app.feature_flags (key, enabled, description) VALUES
    ('sql_translation_scheduler', false, 'Scheduler de traducciones en SQL'),
    ('sql_related',               false, 'Calculo de related_noticias en SQL'),
    ('sql_cooccurrences',         false, 'Recalculo de entity_cooccurrences en SQL'),
    ('sql_topics',                false, 'Clasificacion de topics en SQL'),
    ('sql_alert_scan',            false, 'Scoring de alertas en SQL'),
    ('billing_enabled',           false, 'Planes, cuotas y Stripe'),
    ('watchlists_enabled',        false, 'Vigilancia personalizada')
ON CONFLICT (key) DO NOTHING;