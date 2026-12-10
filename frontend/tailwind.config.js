// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

/** @type {import('tailwindcss').Config} */
export default {
  content: [
    "./index.html",
    "./src/**/*.{js,ts,jsx,tsx}",
  ],
  darkMode: 'class',
  theme: {
    extend: {
      colors: {
        // Override default Tailwind colors to use dark theme
        primary: {
          50: '#E9F7F0',
          100: '#D6EFE3',
          200: '#B7E2CE',
          300: '#8FD0B3',
          400: '#5DB78F',
          500: '#2E8F68',
          600: '#237554',
          700: '#1B5C43',
          800: '#144633',
          900: '#0E3225',
        },
        gray: {
          50: '#F7FAF8',
          100: '#EDF4F0',
          200: '#DDE9E2',
          300: '#C2D4CA',
          400: '#9DB3A8',
          500: '#7A9187',
          600: '#5C7268',
          700: '#43554C',
          800: '#2C3B34',
          900: '#1E2D26',
        },
        rss: {
          bg: {
            main: '#F7FBF9',
            panel: '#FFFFFF',
            secondary: '#EFF6F2',
          },
          green: {
            phosphor: '#2E8F68',
            bright: '#47B881',
            dim: '#DDF1E7',
          },
          text: {
            primary: '#1E2D26',
            secondary: '#6B7F75',
          },
          border: '#D9E8DF',
          amber: '#C98A2E',
          red: '#D65A5A',
          blue: '#5B8FD6',
        }
      },
      backgroundColor: {
        DEFAULT: '#F7FBF9',
        primary: '#FFFFFF',
        secondary: '#EFF6F2',
      },
      textColor: {
        DEFAULT: '#1E2D26',
        secondary: '#6B7F75',
      },
      borderColor: {
        DEFAULT: '#D9E8DF',
      },
      fontFamily: {
        mono: ['JetBrains Mono', 'Fira Code', 'Consolas', 'monospace'],
        sans: ['Inter', 'system-ui', 'Avenir', 'Helvetica', 'Arial', 'sans-serif'],
      },
      animation: {
        'pulse-green': 'pulse-green 2s ease-in-out infinite',
        'scan': 'scan 8s linear infinite',
      },
      keyframes: {
        'pulse-green': {
          '0%, 100%': { opacity: '1' },
          '50%': { opacity: '0.7' },
        },
        'scan': {
          '0%': { transform: 'translateY(-100%)' },
          '100%': { transform: 'translateY(100%)' },
        },
      },
    },
  },
  plugins: [],
}
